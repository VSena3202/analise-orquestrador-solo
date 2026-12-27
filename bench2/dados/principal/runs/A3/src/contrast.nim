## Operação 4: máximo - mínimo na janela recortada, separável.
##
## Vertical: van Herk/Gil-Werman (prefixo do bloco atual + sufixo do anterior) para
## r >= 4 e mínimo/máximo direto, aos pares de linhas, para r <= 3.
## Horizontal: janelas crescentes m[s*f] = min(m[s] deslocado f vezes), no lugar.
import simd, rowio

const
  Batch = 16
  RawStride = 2048 + 32
  TmpStride = 2048 + 256
  Left = 64                       # folga à esquerda de cada linha temporária
  MaxOff = Batch * TmpStride      # distância entre os planos de mínimo e máximo
  TmpSize = 2 * MaxOff
  StateSize = 2048 * 2
  DirectMax = 3

type Plan = object
  levels: int
  factor: array[4, int]
  taps: int

proc makePlan(w: int): Plan =
  ## Escolhe a sequência de fatores (2..4) e toques finais com menos operações.
  var best = high(int)
  var f: array[4, int]
  for code in 0..<256:
    var s = 1
    var cost, n = 0
    var c = code
    var ok = true
    for i in 0..3:
      let v = (c and 3) + 1
      c = c shr 2
      if v == 1:
        if c != 0: ok = false
        break
      f[n] = v
      inc n
      s *= v
      cost += 2 * (v + 1) + 1
    if not ok or s > w: continue
    let t = (w + s - 1) div s
    if t < 2 or t > 5: continue
    cost += 2 * t + 2
    if cost < best:
      best = cost
      result.levels = n
      result.factor = f
      result.taps = t

template tapped(T: static int, p: Bytes, o, s1, s2, s3, s4: int, op: untyped): M256i =
  block:
    var v = op(load(p +! o), load(p +! s1 +! o))
    when T >= 3: v = op(v, load(p +! s2 +! o))
    when T >= 4: v = op(v, load(p +! s3 +! o))
    when T >= 5: v = op(v, load(p +! s4 +! o))
    v

template overRows(first: Bytes, n, len: int, step: untyped) =
  ## Aplica step(p, deslocamento) a cada vetor de cada linha temporária.
  for j in 0..<n:
    var p {.inject.} = first +! (j * TmpStride)
    var left = (len + 31) shr 5
    while left >= 4:
      step(0)
      step(32)
      step(64)
      step(96)
      p = p +! 128
      left -= 4
    while left > 0:
      step(0)
      p = p +! 32
      dec left

proc grow[F: static int](first: Bytes, s, len, n: int) {.noinline.} =
  ## m[x] = min(m[x], m[x+s], ...), F termos, no lugar; idem para os máximos.
  let (s2, s3) = (2 * s, 3 * s)
  template step(o: static int) =
    let lo = tapped(F, p, o, s, s2, s3, 0, min8)
    let hi = tapped(F, p, o + MaxOff, s, s2, s3, 0, max8)
    store(p +! o, lo)
    store(p +! (o + MaxOff), hi)
  overRows(first, n, len, step)

proc finish[T: static int](first: Bytes, s, w, len, n: int) {.noinline.} =
  ## Cobre a janela w com T trechos de comprimento s, o último encostado no fim.
  let
    s1 = if T == 2: w - s else: s
    s2 = if T == 3: w - s else: 2 * s
    s3 = if T == 4: w - s else: 3 * s
    s4 = w - s
  template step(o: static int) =
    let lo = tapped(T, p, o, s1, s2, s3, s4, min8)
    let hi = tapped(T, p, o + MaxOff, s1, s2, s3, s4, max8)
    store(p +! o, sub8(hi, lo))
  overRows(first, n, len, step)

proc horizontal(tmp: Bytes, plan: Plan, width, r, n: int) =
  ## Consome n linhas de mínimos/máximos; o resultado começa em (coluna -r).
  let
    w = 2 * r + 1
    zero = zero256()
    ff = eq8(zero, zero)
    p = tmp +! (Left - r)
  for j in 0..<n:
    let row = tmp +! (j * TmpStride + Left)
    # colunas fora da imagem são neutras
    store(row +! -32, ff)
    store(row +! (MaxOff - 32), zero)
    if r > 32:
      store(row +! -64, ff)
      store(row +! (MaxOff - 64), zero)
    store(row +! width, ff)
    store(row +! (MaxOff + width), zero)
  var s = 1
  for i in 0..<plan.levels:
    let f = plan.factor[i]
    let len = width + w - s * f
    case f
    of 2: grow[2](p, s, len, n)
    of 3: grow[3](p, s, len, n)
    else: grow[4](p, s, len, n)
    s *= f
  case plan.taps
  of 2: finish[2](p, s, w, width, n)
  of 3: finish[3](p, s, w, width, n)
  of 4: finish[4](p, s, w, width, n)
  else: finish[5](p, s, w, width, n)

proc initTmp(tmp: Bytes, width: int) =
  ## Folga direita neutra; o plano de máximos já nasce zerado.
  let zero = zero256()
  let ff = eq8(zero, zero)
  for j in 0..<Batch:
    let row = tmp +! (j * TmpStride + Left)
    for x in countup(width, width + 96, 32): store(row +! x, ff)

# ---------------------------------------------------------------- raios pequenos

proc directPairs[R: static int](raw, tmp: Bytes, width, n: int) {.noinline.} =
  ## raw = linha y-R da primeira saída.
  var x = 0
  while x < width:
    var p = raw +! x
    var q = tmp +! (Left + x)
    var j = 0
    while j < n:
      template pair(o: static int) =
        let first = load(p +! ((o + 1) * RawStride))
        var lo = first
        var hi = first
        unroll(i, 2, 2 * R):
          lo = min8(lo, load(p +! ((o + i) * RawStride)))
          hi = max8(hi, load(p +! ((o + i) * RawStride)))
        store(q +! (o * TmpStride), min8(lo, load(p +! (o * RawStride))))
        store(q +! (o * TmpStride + MaxOff), max8(hi, load(p +! (o * RawStride))))
        store(q +! ((o + 1) * TmpStride), min8(lo, load(p +! ((o + 2 * R + 1) * RawStride))))
        store(q +! ((o + 1) * TmpStride + MaxOff), max8(hi, load(p +! ((o + 2 * R + 1) * RawStride))))
      if n - j > 6:
        pair(0)
        pair(2)
        pair(4)
        pair(6)
        p = p +! (8 * RawStride)
        q = q +! (8 * TmpStride)
        j += 8
      else:
        pair(0)
        p = p +! (2 * RawStride)
        q = q +! (2 * TmpStride)
        j += 2
    x += 32

proc contrastSmall(width, h, r: int) =
  let
    size = TmpSize + (Batch + 2 * DirectMax) * RawStride
    tmp = cast[Bytes](mapMem(size))
    raw = tmp +! TmpSize
    plan = makePlan(2 * r + 1)
  initTmp(tmp, width)
  template row(i: int): Bytes = raw +! (i * RawStride)
  # replicar a linha da borda não altera mínimo nem máximo da janela recortada
  var have = min(r + 1, h)
  readRows(row(r), RawStride, width, have)
  for i in 0..<r: copyRow(row(i), row(r), width)
  for i in have..r: copyRow(row(r + i), row(r + have - 1), width)
  # invariante: row(0..2r) = linhas y-r..y+r
  var y = 0
  var filled = 2 * r + 1
  while y < h:
    let n = min(Batch, h - y)
    let want = n + 2 * r
    let got = min(want - filled, h - have)
    readRows(row(filled), RawStride, width, got)
    have += got
    for i in filled + got..<want: copyRow(row(i), row(i - 1), width)
    case r
    of 1: directPairs[1](raw, tmp, width, n)
    of 2: directPairs[2](raw, tmp, width, n)
    else: directPairs[3](raw, tmp, width, n)
    horizontal(tmp, plan, width, r, n)
    writeRows(tmp +! (Left - r), TmpStride, width, n)
    y += n
    if y < h:
      for i in 0..<2 * r: copyRow(row(i), row(n + i), width)
      filled = 2 * r
  unmapMem(tmp, size)

# ----------------------------------------------------------------- raios grandes

proc suffixes(a: Bytes, strips, step, first, last: int) {.noinline.} =
  ## Em cada faixa, a[i] vira (min, max) das linhas i..last; i < first repete first.
  let zero = zero256()
  let ff = eq8(zero, zero)
  for k in 0..<strips:
    let base = a +! (k * step)
    var p = base +! (last * 64)
    var lo = ff
    var hi = zero
    template one(o: static int) =
      lo = min8(lo, load(p +! (o * 64)))
      hi = max8(hi, load(p +! (o * 64)))
      store(p +! (o * 64), lo)
      store(p +! (o * 64 + 32), hi)
    var n = last - first + 1
    while n >= 8:
      unroll(i, 0, 7): one(-i)
      p = p +! -512
      n -= 8
    while n > 0:
      one(0)
      p = p +! -64
      dec n
    for i in 0..<first:
      store(base +! (i * 64), lo)
      store(base +! (i * 64 + 32), hi)

proc forward[Real: static bool](raw, a, state, tmp: Bytes, strips, step, n: int) {.noinline.} =
  ## a = posição da primeira linha no bloco. Atualiza o prefixo, combina com o
  ## sufixo do bloco anterior em i+1 e guarda a linha crua para o próximo sufixo.
  for k in 0..<strips:
    var
      p = raw +! (k * 32)
      s = a +! (k * step)
      q = tmp +! (Left + k * 32)
      lo = load(state +! (k * 64))
      hi = load(state +! (k * 64 + 32))
    template one(o: static int) =
      when Real:
        let v = load(p +! (o * RawStride))
        lo = min8(lo, v)
        hi = max8(hi, v)
        store(s +! (o * 64), v)
      store(q +! (o * TmpStride), min8(lo, load(s +! (o * 64 + 64))))
      store(q +! (o * TmpStride + MaxOff), max8(hi, load(s +! (o * 64 + 96))))
    var j = n
    while j >= 4:
      unroll(i, 0, 3): one(i)
      p = p +! (4 * RawStride)
      s = s +! 256
      q = q +! (4 * TmpStride)
      j -= 4
    while j > 0:
      one(0)
      p = p +! RawStride
      s = s +! 64
      q = q +! TmpStride
      dec j
    store(state +! (k * 64), lo)
    store(state +! (k * 64 + 32), hi)

proc contrastLarge(width, h, r: int) =
  let
    w = 2 * r + 1
    strips = (width + 31) shr 5
    step = (w + 1) * 64
    size = TmpSize + StateSize + Batch * RawStride + strips * step
    tmp = cast[Bytes](mapMem(size))
    state = tmp +! TmpSize
    raw = state +! StateSize
    a = raw +! (Batch * RawStride)
    plan = makePlan(w)
    zero = zero256()
    ff = eq8(zero, zero)
  initTmp(tmp, width)
  template resetState() =
    for k in 0..<strips:
      store(state +! (k * 64), ff)
      store(state +! (k * 64 + 32), zero)
  for k in 0..<strips: store(a +! (k * step + w * 64), ff)   # sufixo vazio
  resetState()
  # Bloco 0 começa na linha -r. A linha recebida `row` completa a saída row-r.
  var row = 0
  var i = r                       # índice de `row` dentro do bloco
  var pendingFirst = r            # primeira posição existente no bloco
  let total = h + r
  while row < total:
    # um lote pode atravessar blocos, mas lê e escreve de uma vez
    let n = (if row < r: min(Batch, r - row) else: min(Batch, total - row))
    let real = max(0, min(n, h - row))
    readRows(raw, RawStride, width, real)
    var j = 0
    while j < n:
      var m = min(n - j, w - i)
      let isReal = j < real
      if isReal:
        m = min(m, real - j)
        forward[true](raw +! (j * RawStride), a +! (i * 64), state,
                      tmp +! (j * TmpStride), strips, step, m)
      else:
        forward[false](raw, a +! (i * 64), state, tmp +! (j * TmpStride), strips, step, m)
      i += m
      j += m
      if i == w:
        i = 0
        let last = min(w - 1, w - 1 - (row + j - h))
        if last >= pendingFirst: suffixes(a, strips, step, pendingFirst, last)
        pendingFirst = 0
        resetState()
    if row >= r:
      horizontal(tmp, plan, width, r, n)
      writeRows(tmp +! (Left - r), TmpStride, width, n)
    row += n
  unmapMem(tmp, size)

proc contrast*(w, h, r: int) =
  if r == 0:
    # janela de um pixel: máximo == mínimo
    let size = 2 * Batch * RawStride
    let mem = cast[Bytes](mapMem(size))
    var y = 0
    while y < h:
      let n = min(Batch, h - y)
      readRows(mem, RawStride, w, n)
      writeRows(mem +! (Batch * RawStride), RawStride, w, n)
      y += n
    unmapMem(mem, size)
  elif r <= DirectMax: contrastSmall(w, h, r)
  else: contrastLarge(w, h, r)
