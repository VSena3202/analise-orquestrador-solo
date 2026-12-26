## Operação 4: máximo menos mínimo da janela recortada.
##
## Horizontal: janelas de tamanho crescente compostas por sobreposição (max e min são
## idempotentes). Vertical: van Herk/Gil-Werman, com prefixo corrente e sufixos no anel.
## Replicar o pixel da borda equivale a recortar: ele já pertence à janela recortada.
import simd, ioutil

const
  Lead = 64
  Lane = 2048 + 128 + 64          # distância fixa entre a linha de máximos e a de mínimos

type
  Plan = object
    count: int                   # níveis intermediários
    radix, dist: array[3, int]
    last: int                    # combinações no passo final
    off: array[6, int]           # deslocamentos do passo final

proc makePlan(side: int): Plan =
  ## Minimiza cargas + operações + gravações por vetor.
  var best = high(int)
  template consider(a, b, d: int) =
    let p = a * b * d
    if p <= side:
      let f = (side + p - 1) div p
      if f in 2 .. 5:
        # Instruções por 32 pixels; o 4 cobre gravações, laço e custo fixo da linha.
        var cost = 2 * f
        var n = 0
        for g in [a, b, d]:
          if g > 1:
            cost += 2 * g + 4
            inc n
        if cost < best:
          best = cost
          result.count = n
          result.radix = [a, b, d]
          result.last = f
          for j in 0 ..< 6: result.off[j] = min(j * p, side - p)
          result.dist = [1, a, a * b]
  for a in 1 .. 5:
    for b in 1 .. (if a > 1: 5 else: 1):
      for d in 1 .. (if b > 1: 5 else: 1):
        consider(a, b, d)

proc level(A: static int, src, srcMin, dst: Bytes, n: int) {.noinline.} =
  ## Primeiro nível: dst[x] = combinação de src[x .. x+A-1], para x em [0, n); os mínimos
  ## ficam Lane bytes adiante. srcMin recebe o mesmo endereço que src: como argumento à
  ## parte, deixa max e min lerem direto da memória, sem uma carga separada.
  var x = 0
  while x < n:
    template one(o: static int) =
      block:
        var hi = load(src +! (x + o))
        var lo = load(srcMin +! (x + o))
        template comb(k: static int) =
          hi = max8(hi, load(src +! (x + o + k)))
          lo = min8(lo, load(srcMin +! (x + o + k)))
        comb(1)
        when A > 2: comb(2)
        when A > 3: comb(3)
        when A > 4: comb(4)
        store(dst +! (x + o), hi)
        store(dst +! (x + o + Lane), lo)
    one(0)
    one(32)
    x += 64

proc levelInner(A: static int, src, dst: Bytes, d, n: int) =
  ## dst[x] = combinação de src[x], src[x+d], ..., src[x+(A-1)d], com os mínimos de entrada
  ## também Lane bytes adiante de src.
  let
    a1 = src +! d
    a2 = src +! 2 * d
    a3 = src +! 3 * d
    a4 = src +! 4 * d
  var x = 0
  while x < n:
    template one(o: static int) =
      block:
        var hi = load(src +! (x + o))
        var lo = load(src +! (x + o + Lane))
        template comb(p: Bytes) =
          hi = max8(hi, load(p +! (x + o)))
          lo = min8(lo, load(p +! (x + o + Lane)))
        comb(a1)
        when A > 2: comb(a2)
        when A > 3: comb(a3)
        when A > 4: comb(a4)
        store(dst +! (x + o), hi)
        store(dst +! (x + o + Lane), lo)
    one(0)
    one(32)
    x += 64

template pick(a: int, call: untyped) =
  case a
  of 2: (block: (const A {.inject.} = 2; call))
  of 3: (block: (const A {.inject.} = 3; call))
  of 4: (block: (const A {.inject.} = 4; call))
  else: (block: (const A {.inject.} = 5; call))

# O anel e o prefixo intercalam 32 bytes de máximos e 32 de mínimos: um só ponteiro serve
# aos dois, com deslocamento 2x.

type Row = object
  src, srcMin: Bytes             # linhas já reduzidas na horizontal
  pre: Bytes                     # prefixo vertical do bloco corrente
  ring: Bytes                    # posição do anel que recebe a linha
  suf: Bytes                     # sufixo do bloco anterior
  dst: Bytes
  off: array[6, int]

proc finalRow(A: static int, first, keep, suffix, output, shared: static bool,
              row: Row, w: int) {.noinline.} =
  let
    src = row.src
    srcMin = row.srcMin
    pre = row.pre
    ring = row.ring
    suf = row.suf
    dst = row.dst
    a1 = src +! (when shared: 1 else: row.off[1])
    a2 = src +! (when shared: 2 else: row.off[2])
    a3 = src +! (when shared: 3 else: row.off[3])
    a4 = src +! (when shared: 4 else: row.off[4])
  var x = 0
  while x < w:
    var hi = load(src +! x)
    var lo = (when shared: load(srcMin +! x) else: load(src +! (x + Lane)))
    template comb(p: Bytes, k: static int) =
      hi = max8(hi, load(p +! x))
      lo = min8(lo, (when shared: load(srcMin +! (x + k)) else: load(p +! (x + Lane))))
    comb(a1, 1)
    when A > 2: comb(a2, 2)
    when A > 3: comb(a3, 3)
    when A > 4: comb(a4, 4)
    when keep:
      store(ring +! 2 * x, hi)
      store(ring +! (2 * x + 32), lo)
    when not first:
      hi = max8(hi, load(pre +! 2 * x))
      lo = min8(lo, load(pre +! (2 * x + 32)))
    when suffix or not output:
      store(pre +! 2 * x, hi)
      store(pre +! (2 * x + 32), lo)
    when suffix:
      hi = max8(hi, load(suf +! 2 * x))
      lo = min8(lo, load(suf +! (2 * x + 32)))
    when output: store(dst +! x, subs8(hi, lo))
    x += 32

proc suffixes(ring: Bytes, rowLen, first, last: int) =
  ## Acumula ring[last-1 .. first] a partir de ring[last].
  let stop = ring +! first * rowLen
  let start = ring +! last * rowLen
  var x = 0
  while x + 192 < rowLen:
    var p = start +! x
    let e = stop +! x
    var
      a0 = load(p)
      b0 = load(p +! 32)
      a1 = load(p +! 64)
      b1 = load(p +! 96)
      a2 = load(p +! 128)
      b2 = load(p +! 160)
      a3 = load(p +! 192)
      b3 = load(p +! 224)
    template pair(a, b: M256i, o: static int) =
      a = max8(a, load(p +! o))
      b = min8(b, load(p +! (o + 32)))
      store(p +! o, a)
      store(p +! (o + 32), b)
    template climb() =
      p = p +! -rowLen
      pair(a0, b0, 0)
      pair(a1, b1, 64)
      pair(a2, b2, 128)
      pair(a3, b3, 192)
    if ((last - first) and 1) != 0: climb()
    while p != e:
      climb()
      climb()
    x += 256
  while x < rowLen:
    var p = start +! x
    let e = stop +! x
    var a = load(p)
    var b = load(p +! 32)
    while p != e:
      p = p +! -rowLen
      a = max8(a, load(p))
      b = min8(b, load(p +! 32))
      store(p, a)
      store(p +! 32, b)
    x += 64

proc zeroFrame(w, h: int) =
  ## Raio 0: a janela tem um único pixel.
  const Chunk = 32768
  let mem = arena(Chunk)
  var left = w * h
  while left > 0:
    let n = min(left, Chunk)
    readExact(mem, n)
    left -= n
  left = w * h
  fill(mem, min(left, Chunk), zero())
  while left > 0:
    let n = min(left, Chunk)
    writeAll(mem, n)
    left -= n

proc contrastFrame*(w, h, r: int) =
  if r == 0:
    zeroFrame(w, h)
    return
  let
    side = 2 * r + 1
    plan = makePlan(side)
    rowLen = 2 * roundUp(w, 32)
    slots = min(side, h + r)
    batch = min(h, max(1, 32768 div w))
    ring = arena(slots * rowLen)
    pre = scratch(rowLen + 4 * Lane + 2 * batch * w + 4 * Lead + 256)
    tmp = pre +! rowLen
    inBuf = tmp +! (4 * Lane + Lead)
    outBuf = inBuf +! (batch * w + 2 * Lead + 64)
  var
    inRow, inCount, outRow = 0
    left = h
  template flushRow() =
    inc outRow
    if outRow == batch:
      writeAll(outBuf, batch * w)
      outRow = 0

  # A linha y ocupa a posição (y + r) mod side; as posições 0..r-1 do primeiro bloco são
  # linhas virtuais e equivalem à posição r.
  template sufStart(blockIdx, s: int): int =
    if blockIdx == 0: max(s, r) else: s

  var
    row: Row
    blk = 0
    j = r - 1                    # posição da linha y no bloco vertical blk
  row.pre = pre
  row.off = plan.off
  for y in 0 ..< h:
    if inRow == inCount:
      inCount = min(batch, left)
      readExact(inBuf, inCount * w)
      left -= inCount
      inRow = 0
    let line = inBuf +! inRow * w
    inc inRow
    # Margens replicadas; a direita invade linhas ainda não usadas e é restaurada.
    let
      right = line +! w
      keep0 = load(right)
      keep1 = load(right +! 32)
      vl = set8(line[0])
      vr = set8(line[w - 1])
    store(line +! -64, vl)
    store(line +! -32, vl)
    store(right, vr)
    store(right +! 32, vr)
    var
      a = line +! -r
      span = w + 2 * r
    for k in 0 ..< plan.count:
      let
        dm = tmp +! (k and 1) * 2 * Lane
        d = plan.dist[k]
      span -= (plan.radix[k] - 1) * d
      if k == 0:
        pick(plan.radix[k]):
          level(A, a, a, dm, span)
      else:
        pick(plan.radix[k]):
          levelInner(A, a, dm, d, span)
      a = dm
    inc j
    if j == side:
      j = 0
      inc blk
    row.src = a
    row.srcMin = a
    row.ring = ring +! j * rowLen
    row.dst = outBuf +! outRow * w
    template go(first, keep, suffix, output: static bool) =
      if plan.count == 0:
        pick(plan.last):
          finalRow(A, first, keep, suffix, output, true, row, w)
      else:
        pick(plan.last):
          finalRow(A, first, keep, suffix, output, false, row, w)
    if j == side - 1:
      go(false, true, false, true)
      flushRow()
    elif blk == 0:
      if y == 0: go(true, true, false, false)
      else: go(false, true, false, false)
    else:
      let s = sufStart(blk - 1, j + 1)
      row.suf = ring +! s * rowLen
      if j == 0: go(true, false, true, true)
      else: go(false, true, true, true)
      flushRow()
    store(right, keep0)
    store(right +! 32, keep1)
    if j == side - 1:
      suffixes(ring, rowLen, (if blk == 0: r else: 1), side - 1)

  # Linhas finais: a janela já não recebe linhas novas.
  var preValid = (h - 1 + r) mod side != side - 1
  for y in max(0, h - r) ..< h:
    let
      i = y + 2 * r
      blk = i div side
      j = i mod side
      o = outBuf +! outRow * w
    if j == 0:
      if preValid:
        # O bloco anterior terminou com linhas virtuais.
        let lastSlot = (h - 1 + r) mod side
        let f = if blk == 1: r else: 1
        if lastSlot > f: suffixes(ring, rowLen, f, lastSlot)
      preValid = false
    let useSuf = blk > 0 and j < side - 1
    let s = if useSuf: sufStart(blk - 1, j + 1) else: 0
    var x = 0
    while x < w:
      var
        hi = zero()
        lo = set8(255)
      if preValid:
        hi = load(pre +! 2 * x)
        lo = load(pre +! (2 * x + 32))
      if useSuf:
        hi = max8(hi, load(ring +! (s * rowLen + 2 * x)))
        lo = min8(lo, load(ring +! (s * rowLen + 2 * x + 32)))
      store(o +! x, subs8(hi, lo))
      x += 32
    flushRow()
  if outRow > 0: writeAll(outBuf, outRow * w)
