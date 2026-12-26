## Máx - mín na janela (2r+1)² recortada. Separável, em fluxo:
## horizontal por composição de passadas (alcance L -> até (k+1)L) e vertical
## por van Herk/Gil-Werman em tiras de 64 colunas sobre um anel de linhas.
import std/macros
import io, simd


const
  Chunk = 16      # linhas lidas/escritas por vez
  MaxW = 127
  Gap = 4096      # distância entre os rascunhos de máximo e de mínimo
  MaxK = 5
  DirectW = 11    # até esta altura de janela o vertical é direto
  DirectSS = 4096 # passo fixo das linhas no modo direto
  DirectMin = 2048

type
  Step = object
    prev, k: int

func buildPlan(): array[MaxW + 1, Step] =
  ## plan[t]: último passo (k operandos) da forma mais barata de obter alcance t.
  ## Custo em meias instruções por 32 pixels: 2(k+2) + laço.
  var cost: array[MaxW + 1, int]
  for t in 2 .. MaxW:
    cost[t] = high(int)
    for k in 1 .. MaxK:
      for p in 1 ..< t:
        if (k + 1) * p >= t:
          let c = cost[p] + 2 * (k + 2) + 1
          if c < cost[t]:
            cost[t] = c
            result[t] = Step(prev: p, k: k)

const plan = buildPlan()

template load(p: uint): M256i = mm256_loadu_si256(cast[pointer](p))
template store(p: uint, v: M256i) = mm256_storeu_si256(cast[pointer](p), v)

template combine(op: untyped, s, dst: uint) =
  var v0 {.noinit.}, v1 {.noinit.}: M256i
  v0 = load(s)
  v1 = load(s + 32)
  v0 = op(v0, load(s + uint(d1)))
  v1 = op(v1, load(s + uint(d1 + 32)))
  when K >= 2:
    v0 = op(v0, load(s + uint(d2)))
    v1 = op(v1, load(s + uint(d2 + 32)))
  when K >= 3:
    v0 = op(v0, load(s + uint(d3)))
    v1 = op(v1, load(s + uint(d3 + 32)))
  when K >= 4:
    v0 = op(v0, load(s + uint(d4)))
    v1 = op(v1, load(s + uint(d4 + 32)))
  when K >= 5:
    v0 = op(v0, load(s + uint(d5)))
    v1 = op(v1, load(s + uint(d5 + 32)))
  store(dst, v0)
  store(dst + 32, v1)

proc hpass[K, d1, d2, d3, d4, d5: static int](smax, smin, dmax, dmin: uint, n: int) =
  ## dst[x] = op(src[x], src[x+d1], ...), x em [0, n), n múltiplo de 64.
  ## Pode ser feito no próprio lugar (só lê à frente).
  var x = 0'u
  while x + 128 <= uint(n):
    combine(mm256_max_epu8, smax + x, dmax + x)
    combine(mm256_max_epu8, smax + x + 64, dmax + x + 64)
    combine(mm256_min_epu8, smin + x, dmin + x)
    combine(mm256_min_epu8, smin + x + 64, dmin + x + 64)
    x += 128
  if x < uint(n):
    combine(mm256_max_epu8, smax + x, dmax + x)
    combine(mm256_min_epu8, smin + x, dmin + x)
    x += 64

func offset(t, i: int): int =
  ## i-ésimo deslocamento do passo que leva o alcance plan[t].prev até t.
  if i > plan[t].k: 0 else: i * (t - plan[t].prev) div plan[t].k

macro staticFor(name: untyped, lo, hi: static int, body: untyped): untyped =
  result = newStmtList()
  for v in lo ..< hi:
    result.add nnkBlockStmt.newTree(newEmptyNode(), newStmtList(
      newConstStmt(name, newLit(v)), body.copyNimTree))

macro dispatch(t: int, smax, smin, dmax, dmin: uint, n: int): untyped =
  ## case t of 2..MaxW, cada ramo com deslocamentos constantes.
  result = nnkCaseStmt.newTree(t)
  for v in 2 .. MaxW:
    let s = plan[v]
    let f = nnkBracketExpr.newTree(bindSym"hpass", newLit(s.k))
    for i in 1 .. MaxK:
      f.add newLit(offset(v, i))
    result.add nnkOfBranch.newTree(newLit(v),
      newStmtList(newCall(f, smax, smin, dmax, dmin, n)))
  result.add nnkElse.newTree(newStmtList(
    newCall(nnkBracketExpr.newTree(bindSym"hpass", newLit(1), newLit(0),
      newLit(0), newLit(0), newLit(0), newLit(0)), smax, smin, dmax, dmin, n)))

proc runPass(t: int, smax, smin, dmax, dmin: uint, n: int) =
  dispatch(t, smax, smin, dmax, dmin, n)

template fill(p: uint, c: int8, n: int) =
  ## n múltiplo de 32. Evita o memset (rep stosb conta uma instrução por byte).
  let v = mm256_set1_epi8(c)
  var i = 0'u
  while i < uint(n):
    store(p + i, v)
    i += 32

template sufStrip(nv: static int, op: untyped) {.dirty.} =
  ## Uma tira de nv vetores, um tipo (máx ou mín), da linha last-1 até first.
  var p = col + uint(lastSlot * ss)
  var a0, a1, a2, a3 {.noinit.}: M256i
  a0 = load(p)
  a1 = load(p + 32)
  when nv == 4:
    a2 = load(p + 64)
    a3 = load(p + 96)
  template sufRow(q: uint) =
    a0 = op(a0, load(q))
    store(q, a0)
    a1 = op(a1, load(q + 32))
    store(q + 32, a1)
    when nv == 4:
      a2 = op(a2, load(q + 64))
      store(q + 64, a2)
      a3 = op(a3, load(q + 96))
      store(q + 96, a3)
  var j = last - 1
  var slot = lastSlot - 1
  while j >= first:
    if slot < 0: slot = slots - 1
    var len = min(slot + 1, j - first + 1)
    p = col + uint(slot * ss)
    j -= len
    slot -= len
    if (len and 1) != 0:
      sufRow(p)
      p -= uint(ss)
    len = len shr 1
    while len > 0:
      sufRow(p)
      sufRow(p - uint(ss))
      p -= uint(2 * ss)
      dec len

proc suffixBlock(ring: uint, st, slots, first, count: int) =
  ## Transforma as linhas [first, first+count) do anel em máx/mín de sufixo.
  if count < 2: return
  let ss = 2 * st
  let last = first + count - 1
  let lastSlot = last mod slots
  var x = 0
  while x + 128 <= st:
    block:
      let col = ring + uint(x)
      sufStrip(4, mm256_max_epu8)
    block:
      let col = ring + uint(x + st)
      sufStrip(4, mm256_min_epu8)
    x += 128
  if x < st:
    block:
      let col = ring + uint(x)
      sufStrip(2, mm256_max_epu8)
    block:
      let col = ring + uint(x + st)
      sufStrip(2, mm256_min_epu8)

proc outRun(nw, suf, pref, dst: uint, st, rows: int) =
  ## Para cada linha j: prefixo ∘= nova[j]; dst[j] = máx(pref, suf[j]) - mín(...).
  let ust = uint(st)
  let ss = 2 * ust
  var x = 0'u
  while x < ust:
    var a0 = load(pref + x)
    var a1 = load(pref + x + 32)
    var b0 = load(pref + x + ust)
    var b1 = load(pref + x + ust + 32)
    var n = nw + x
    let delta = suf - nw          # sufixo e linhas novas andam juntos
    var o = dst + x
    template outRow(n, o: uint) =
      a0 = mm256_max_epu8(a0, load(n))
      a1 = mm256_max_epu8(a1, load(n + 32))
      b0 = mm256_min_epu8(b0, load(n + ust))
      b1 = mm256_min_epu8(b1, load(n + ust + 32))
      let sf = n + delta
      store(o, mm256_sub_epi8(mm256_max_epu8(a0, load(sf)),
                              mm256_min_epu8(b0, load(sf + ust))))
      store(o + 32, mm256_sub_epi8(mm256_max_epu8(a1, load(sf + 32)),
                                   mm256_min_epu8(b1, load(sf + ust + 32))))
    var left = rows
    if (left and 1) != 0:
      outRow(n, o)
      n += ss
      o += ust
    left = left shr 1
    while left > 0:
      outRow(n, o)
      outRow(n + ss, o + ust)
      n += 2 * ss
      o += 2 * ust
      dec left
    store(pref + x, a0)
    store(pref + x + 32, a1)
    store(pref + x + ust, b0)
    store(pref + x + ust + 32, b1)
    x += 64

proc direct[K: static int](q0, o0, o1: uint, st: int) =
  ## Duas saídas por vez sobre K+1 linhas contíguas de passo DirectSS. O miolo
  ## 1..K-1 é comum; o0 junta a linha 0, o1 junta a linha K.
  var x = 0'u
  while x < uint(st):
    let q = q0 + x
    template at(i, off: static int): M256i = load(q + uint(i * DirectSS + off))
    template half(c0, c1: untyped, base: static int, op: untyped) =
      c0 = at(1, base)
      c1 = at(1, base + 32)
      staticFor(i, 2, K):
        c0 = op(c0, at(i, base))
        c1 = op(c1, at(i, base + 32))
    var a0, a1, a2, a3, c0, c1 {.noinit.}: M256i
    half(c0, c1, 0, mm256_max_epu8)
    a0 = mm256_max_epu8(c0, at(0, 0))
    a1 = mm256_max_epu8(c1, at(0, 32))
    a2 = mm256_max_epu8(c0, at(K, 0))
    a3 = mm256_max_epu8(c1, at(K, 32))
    half(c0, c1, DirectMin, mm256_min_epu8)
    store(o0 + x, mm256_sub_epi8(a0, mm256_min_epu8(c0, at(0, DirectMin))))
    store(o0 + x + 32, mm256_sub_epi8(a1, mm256_min_epu8(c1, at(0, DirectMin + 32))))
    store(o1 + x, mm256_sub_epi8(a2, mm256_min_epu8(c0, at(K, DirectMin))))
    store(o1 + x + 32, mm256_sub_epi8(a3, mm256_min_epu8(c1, at(K, DirectMin + 32))))
    x += 64

proc zeros(w, h: int) =
  let
    st = (w + 31) and not 31
    size = st * Chunk
    buf = arena(2 * size)
    zero = cast[uint](buf) + uint(size)
  fill(zero, 0, size)
  var y = 0
  while y < h:
    let m = min(Chunk, h - y)
    readRows(buf, w, w, m)
    writeRows(cast[pointer](zero), w, w, m)
    y += m

proc runOp4*(w, h, r: int) =
  if r == 0:
    zeros(w, h)
    return
  let
    rh = min(r, w - 1)
    rv = min(r, h - 1)
    wh = 2 * rh + 1
    wv = 2 * rv + 1
    st = (w + 63) and not 63
    isDirect = wv >= 3 and wv <= DirectW
    ss = if isDirect: DirectSS else: 2 * st
    mn = if isDirect: DirectMin else: st     # início do mínimo dentro da linha
    total = h + 2 * rv                       # linhas com as virtuais
    slots = if isDirect: min(wv + 32, total + 1) else: min(wv + Chunk, total)
    rawStride = (64 + rh + w + 128 + 31) and not 31

  # sequência de passadas horizontais (alcances, do último ao primeiro)
  var reach: array[8, int]
  var np = 0
  var t = wh
  while t > 1:
    reach[np] = t
    t = plan[t].prev
    inc np
  if np == 0:                                # W = 1
    reach[0] = 1
    np = 1

  let
    ringBytes = slots * ss
    rawBytes = Chunk * rawStride
    outBytes = Chunk * st
    mem = arena(ringBytes + 2 * st + outBytes + rawBytes + 2 * Gap)
    ring = cast[uint](mem)
    pref = ring + uint(ringBytes)
    outBuf = pref + uint(2 * st)
    raw = outBuf + uint(outBytes)
    scratch = raw + uint(rawBytes)

  var
    made = 0          # linhas (com virtuais) já no anel
    madeSlot = 0
    loaded = 0        # linhas da imagem já lidas
    rawRow = raw + uint(64)

  template produce(upTo: int) =
    while made < upTo:
      let dmax = ring + uint(madeSlot * ss)
      let dmin = dmax + uint(mn)
      let q = made - rv
      if q < 0 or q >= h:
        fill(dmax, 0, st)
        fill(dmin, -1, st)
      else:
        if q == loaded:
          let m = min(Chunk, h - loaded)
          readRows(cast[pointer](raw + 64), rawStride, w, m)
          loaded += m
          rawRow = raw + 64
        # bordas replicadas: a janela recortada sempre contém o pixel da borda
        let left = mm256_set1_epi8(cast[int8](cast[ptr uint8](rawRow)[]))
        let right = mm256_set1_epi8(cast[int8](cast[ptr uint8](rawRow + uint(w - 1))[]))
        store(rawRow - 64, left)
        store(rawRow - 32, left)
        store(rawRow + uint(w), right)
        store(rawRow + uint(w + 32), right)
        store(rawRow + uint(w + 64), right)
        store(rawRow + uint(w + 96), right)
        var smax = rawRow - uint(rh)
        var smin = smax
        var i = np - 1
        while i > 0:
          let need = w + wh - reach[i]       # posições usadas pela próxima
          let n = (min(need, w + rh) + 63) and not 63
          runPass(reach[i], smax, smin, scratch, scratch + Gap, n)
          if n < need:
            # daqui em diante a janela só vê a borda direita replicada
            var q = uint(n)
            while q < uint(need):
              store(scratch + q, right)
              store(scratch + Gap + q, right)
              q += 32
          smax = scratch
          smin = scratch + Gap
          dec i
        runPass(reach[0], smax, smin, dmax, dmin, st)
        rawRow += uint(rawStride)
      inc made
      inc madeSlot
      if madeSlot == slots: madeSlot = 0

  var y = 0
  var blockStart = 0
  var outRows = 0

  if isDirect:
    var first = 0                            # linha (com virtuais) no slot 0
    while y < h:
      let pair = y + 1 < h
      let last = if pair: wv else: wv - 1
      if y + wv - first >= slots:
        # sem anel: traz as linhas ainda úteis para o começo
        for j in 0 ..< made - y:
          let src = ring + uint((y - first + j) * ss)
          let to = ring + uint(j * ss)
          var i = 0'u
          while i < uint(st):
            store(to + i, load(src + i))
            store(to + i + uint(mn), load(src + i + uint(mn)))
            i += 32
        first = y
        madeSlot = made - y
      produce(y + last + 1)
      let q = ring + uint((y - first) * ss)
      let o0 = outBuf + uint(outRows * st)
      var o1 = o0 + uint(st)
      if not pair:
        # última linha ímpar: repete a anterior e descarta a segunda saída
        let dup = q + uint(wv * ss)
        var i = 0'u
        while i < uint(st):
          store(dup + i, load(dup - uint(ss) + i))
          store(dup + i + uint(mn), load(dup - uint(ss) + i + uint(mn)))
          i += 32
        o1 = scratch
      case wv
      of 3: direct[3](q, o0, o1, st)
      of 5: direct[5](q, o0, o1, st)
      of 7: direct[7](q, o0, o1, st)
      of 9: direct[9](q, o0, o1, st)
      else: direct[11](q, o0, o1, st)
      let m = if pair: 2 else: 1
      y += m
      outRows += m
      if outRows == Chunk or y == h:
        writeRows(cast[pointer](outBuf), st, w, outRows)
        outRows = 0
    return

  while y < h:
    produce(blockStart + wv)
    suffixBlock(ring, st, slots, blockStart, wv)
    fill(pref, 0, st)
    fill(pref + uint(st), -1, st)
    let blockEnd = min(blockStart + wv, h)
    while y < blockEnd:
      let sufSlot = y mod slots
      var m = min(min(blockEnd - y, Chunk - outRows), slots - sufSlot)
      var nw = pref
      if y == blockStart:
        m = 1                                # só o sufixo (prefixo vazio)
      else:
        let newRow = y + 2 * rv
        let newSlot = newRow mod slots
        m = min(m, slots - newSlot)
        produce(newRow + m)
        nw = ring + uint(newSlot * ss)
      outRun(nw, ring + uint(sufSlot * ss), pref, outBuf + uint(outRows * st),
             st, m)
      y += m
      outRows += m
      if outRows == Chunk or y == h:
        writeRows(cast[pointer](outBuf), st, w, outRows)
        outRows = 0
    blockStart += wv
