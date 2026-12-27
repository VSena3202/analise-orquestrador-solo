## Operação 1: reconstrução de linhas (filtros 0..4), no próprio buffer de leitura.
##
## Filtros 0, 1 e 2 são vetorizados ao longo da linha. Os filtros 3 e 4 dependem do
## vizinho esquerdo, então 32 linhas avançam juntas, uma por faixa do registrador:
##   * onda homogênea: linhas do mesmo filtro cuja linha de cima já está pronta;
##   * onda enviesada: linhas encadeadas, cada faixa uma coluna atrás da anterior,
##     de modo que o vizinho superior é a saída da faixa de cima no passo anterior.
## A escolha compara o custo por linha das ondas possíveis; as linhas vivem num anel.
import simd, rowio

const
  MaxSlots = MaxIov
  RingBytes = 640 * 1024    # o anel cresce em linhas quando elas são curtas
  LeftPad = 32              # zeros à esquerda (colunas negativas da onda)
  RightPad = 48             # a onda escreve além do fim da linha
  CostAvg = 32               # instruções por coluna em cada onda
  CostPaeth = 41
  CostMixed = 56

type
  Lanes = object
    n: int
    row, up: array[32, Bytes]
    filt: array[32, uint8]
    head: array[32, uint8]          # 255: linha de cima vem da memória
    y: array[32, int32]
  Queue = object                    # linhas prontas para a onda homogênea
    first, last: int
    y: array[2048, int32]

proc filterSub(p: Bytes, w: int) {.noinline.} =
  let
    mul = set1x16(addLowByte)        # soma o byte baixo de cada palavra ao alto
    s0 = bytes16x2([128'u8, 128, 1, 1, 128, 128, 5, 5, 128, 128, 9, 9, 128, 128, 13, 13])
    s1 = bytes16x2([128'u8, 128, 128, 128, 3, 3, 3, 3, 128, 128, 128, 128, 11, 11, 11, 11])
    s2 = bytes16x2([128'u8, 128, 128, 128, 128, 128, 128, 128, 7, 7, 7, 7, 7, 7, 7, 7])
    s3 = set1x8(cchar(15))
  var
    x = 0
    carry = zero256()
    tot = zero256()
  template step(o: static int) =
    var t = mullo16(load(p +! x +! o), mul)
    t = add8(t, shuffle8(t, s0))
    t = add8(t, shuffle8(t, s1))
    t = add8(t, shuffle8(t, s2))
    let cur = shuffle8(t, s3)
    carry = add8(add8(carry, tot), perm2x128(tot, cur, 0x21))
    tot = cur
    store(p +! x +! o, add8(t, carry))
  while x + 96 < w:
    step(0)
    step(32)
    step(64)
    step(96)
    x += 128
  while x < w:
    step(0)
    x += 32

proc filterUp(p, up: Bytes, w: int) {.noinline.} =
  var x = 0
  template step(o: static int) =
    store(p +! x +! o, add8(load(p +! x +! o), load(up +! x +! o)))
  while x + 96 < w:
    step(0)
    step(32)
    step(64)
    step(96)
    x += 128
  while x < w:
    step(0)
    x += 32

proc scalarAvg(p, up: Bytes, w: int) =
  var a = 0'u32
  for x in 0..<w:
    a = uint32(uint8(((a + uint32(up[x])) shr 1) + uint32(p[x])))
    p[x] = uint8(a)

template gather(v: untyped, ptrs: untyped, t: int) =
  ## v[i] = byte da coluna t+i de cada uma das 32 linhas.
  block:
    template rows(j: static int): M256i =
      inserti128(cast256(load16(ptrs[j] +! t)), load16(ptrs[j + 16] +! t), 1)
    template column(i: static int, x: M256i) = v[i] = x
    transposeStream(rows, column)

template scatter(v: untyped, ptrs: untyped, t: int) =
  block:
    template columns(i: static int): M256i = v[i]
    template line(j: static int, x: M256i) =
      let u = x
      store16(ptrs[j] +! t, cast128(u))
      store16(ptrs[j + 16] +! t, extracti128(u, 1))
    transposeStream(columns, line)

template paeth(a, b, c: M256i): M256i =
  ## Com x = c-min e y = max-c (saturados): min se 2y <= x, max se 2x <= y, senão c.
  ## Fora do intervalo [min, max] a saturação já leva ao extremo correto, e nos
  ## empates |pa|=|pb| ou o preditor é c (distância 0) ou a = b.
  block:
    let
      lo = min8(a, b)
      hi = max8(a, b)
      x = subs8(c, lo)
      y = subs8(hi, c)
      useLo = eq8(max8(adds8(y, y), x), x)
      useHi = eq8(max8(adds8(x, x), y), y)
    blendv8(blendv8(c, lo, useLo), hi, useHi)

proc waveAvg(l: ptr Lanes, w: int) {.noinline.} =
  let one = set1x8(cchar(1))
  var cur = zero256()
  var t = 0
  while t < w:
    var x {.noinit.}, u {.noinit.}: array[16, M256i]
    gather(u, l.up, t)
    gather(x, l.row, t)
    unroll(i, 0, 15):
      cur = add8(x[i], sub8(avg8(cur, u[i]), (cur xor u[i]) and one))
      x[i] = cur
    scatter(x, l.row, t)
    t += 16

proc wavePaeth(l: ptr Lanes, w: int) {.noinline.} =
  var cur = zero256()
  var diag = zero256()
  var t = 0
  while t < w:
    var x {.noinit.}, u {.noinit.}: array[16, M256i]
    gather(u, l.up, t)
    gather(x, l.row, t)
    unroll(i, 0, 15):
      let b = u[i]
      cur = add8(x[i], paeth(cur, b, diag))
      diag = b
      x[i] = cur
    scatter(x, l.row, t)
    t += 16

proc waveMixed[Single, Avg, Paeth: static bool](l: ptr Lanes, w: int) {.noinline.} =
  ## Single: só a faixa 0 busca a linha de cima na memória.
  ## Avg, Paeth: se há faixas com filtro 3 e com filtro 4 (o 2 sempre é aceito).
  var m3, m4, m24: array[32, uint8]
  var row, up: array[32, Bytes]
  for j in 0..31:
    if l.filt[j] == 3: m3[j] = 255
    if l.filt[j] == 4: m4[j] = 255
    if l.filt[j] == 4 or l.filt[j] == 2: m24[j] = 255
    row[j] = l.row[j] +! -j
    up[j] = l.up[j] +! -j
  let
    k3 = bytes32(m3)
    k4 = bytes32(m4)
    k24 = bytes32(m24)
    o3 = k3 and set1x8(cchar(1))
    heads = bytes32(l.head)
  var cur = zero256()
  var diag = zero256()
  var t = 0
  while t < w + 31:
    var x {.noinit.}, u {.noinit.}: array[16, M256i]
    when not Single: gather(u, up, t)
    gather(x, row, t)
    unroll(i, 0, 15):
      when Single:
        # a metade baixa traz up[t+i] no byte 15
        let b = alignr(cur, perm2x128(cur, load(up[0] +! t +! (i - 15)), 0x02), 15)
      else:
        let b = andnot(heads, alignr(cur, perm2x128(cur, cur, 0x08), 15)) or u[i]
      let b24 = b and k24
      let pred = when Paeth: paeth(cur and k4, b24, diag and k4) else: b24
      when Avg:
        let avg = sub8(avg8(cur, b) and k3, (cur xor b) and o3)
        cur = add8(add8(x[i], pred), avg)
      else: cur = add8(x[i], pred)
      diag = b24
      x[i] = cur
    scatter(x, row, t)
    t += 16

proc unfilter*(w, h: int) =
  let
    stride = (LeftPad + w + RightPad + 31) and not 31
    slots = min(min(MaxSlots, RingBytes div stride), h + 1)
    size = (slots + 1) * stride + 64
    mem = cast[Bytes](mapMem(size))
    base = mem +! LeftPad
    zeros = base +! (slots * stride)          # linha -1 e faixas ociosas
  var
    filt {.noinit.}: array[MaxSlots, uint8]
    done {.noinit.}: array[MaxSlots, bool]
    ready {.noinit.}: array[2, Queue]         # filtros 3 e 4 com vizinha pronta
    l {.noinit.}: Lanes
    pending = 0                               # linhas lidas e não resolvidas
    front = 0                                 # primeira delas
    readTo = 0
    written = 0
  for q in ready.mitems:
    q.first = 0
    q.last = 0
  template slot(y: int): int = y mod slots
  template rowPtr(y: int): Bytes = base +! (slot(y) * stride)
  template upPtr(y: int): Bytes = (if y == 0: zeros else: rowPtr(y - 1))
  template push(q: Queue, v: int) =
    q.y[q.last] = int32(v)
    inc q.last
  template add(yy: int, u: Bytes, f: uint8, isHead: bool) =
    let j = l.n
    l.y[j] = int32(yy)
    l.row[j] = rowPtr(yy)
    l.up[j] = u
    l.filt[j] = f
    l.head[j] = if isHead: 255 else: 0
    inc l.n

  while written < h:
    # 1. completa o anel; a linha written-1 é preservada como vizinha superior
    let got = min(h, written + slots - (if written > 0: 1 else: 0)) - readTo
    if got > 0:
      for i in 0..<got: setRow(i, rowPtr(readTo + i) +! -1, w + 1)
      readIov(got, w + 1)
      var ok = readTo == 0 or done[slot(readTo - 1)]
      for y in readTo..<readTo + got:
        let s = slot(y)
        let p = base +! (s * stride)
        let f = p[-1]
        p[-1] = 0
        filt[s] = f
        if f == 1:
          filterSub(p, w)
          ok = true
        elif f == 0: ok = true
        elif ok:
          if f == 2: filterUp(p, upPtr(y), w)
          else:
            push(ready[f - 3], y)
            ok = false
        done[s] = ok
        if not ok: inc pending
      readTo += got
    # 2. ondas, enquanto houver uma cheia ou a saída estiver travada
    while true:
      while front < readTo and done[slot(front)]: inc front
      if pending == 0: break
      let
        nAvg = min(ready[0].last - ready[0].first, 32)
        nPaeth = min(ready[1].last - ready[1].first, 32)
      var
        pick = if nAvg * CostPaeth >= nPaeth * CostAvg: 0 else: 1
        singleHead = true
      l.n = 0
      if min(pending, 32) * (if pick == 0: CostAvg else: CostPaeth) >
          (if pick == 0: nAvg else: nPaeth) * CostMixed:
        # talvez a onda mista renda mais: monta suas faixas em ordem de linha
        var y = front
        while y < readTo and l.n < 32:
          if not done[slot(y)]:
            let f = filt[slot(y)]
            # um filtro 2 só entra na onda se alguma linha adiante depender dele
            var need = f != 2
            if not need:
              var k = y + 1
              while k < readTo and not done[slot(k)]:
                if filt[slot(k)] != 2:
                  need = true
                  break
                inc k
            if need:
              let u = upPtr(y)
              let linked = l.n > 0 and l.row[l.n - 1] == u
              if not linked and l.n > 0: singleHead = false
              add(y, (if linked: zeros else: u), f, not linked)
          inc y
        let cost = if singleHead: CostMixed - 9 else: CostMixed
        if l.n * CostAvg > nAvg * cost and l.n * CostPaeth > nPaeth * cost: pick = 2
      let n = if pick == 0: nAvg elif pick == 1: nPaeth else: l.n
      # Com linhas por ler, espera juntar mais faixas se a saída pode avançar.
      if n < 32 and readTo < h and front - written >= slots div 4: break
      if pick < 2:
        l.n = 0
        let q = addr ready[pick]
        for i in 0..<n:
          let y = int(q.y[q.first + i])
          add(y, upPtr(y), 0, true)
        q.first += n
      if pick == 0 and n * 5 < CostAvg:
        for j in 0..<n: scalarAvg(l.row[j], l.up[j], w)
      else:
        for j in n..31:                       # faixas ociosas: zeros sobre zeros
          l.row[j] = zeros
          l.up[j] = zeros
          l.filt[j] = 0
          l.head[j] = 0
        if pick == 0: waveAvg(addr l, w)
        elif pick == 1: wavePaeth(addr l, w)
        else:
          var has = [false, false, false, false, false]
          for j in 0..<n: has[l.filt[j]] = true
          template go(single: static bool) =
            if not has[3]: waveMixed[single, false, true](addr l, w)
            elif not has[4]: waveMixed[single, true, false](addr l, w)
            else: waveMixed[single, true, true](addr l, w)
          if singleHead: go(true)
          else: go(false)
      # 3. marca as linhas feitas e destrava as de baixo
      pending -= n
      for j in 0..<n: done[slot(int(l.y[j]))] = true
      if pick == 2:
        for q in ready.mitems:
          let last = q.last
          q.last = q.first
          for i in q.first..<last:
            if not done[slot(int(q.y[i]))]: push(q, int(q.y[i]))
      for j in 0..<n:
        var z = int(l.y[j]) + 1
        while z < readTo and not done[slot(z)]:
          let f = filt[slot(z)]
          if f != 2:
            push(ready[f - 3], z)
            break
          filterUp(rowPtr(z), upPtr(z), w)
          done[slot(z)] = true
          dec pending
          inc z
    # 4. envia o prefixo pronto
    let n = front - written
    for i in 0..<n: setRow(i, rowPtr(written + i), w)
    if n > 0: writeIov(n, w)
    written = front
  unmapMem(mem, size)
