## Média para r = 1..5 (janelas de até 121 pixels): a soma horizontal sai direto dos
## bytes, sem prefixo, e as faixas de 32 colunas são percorridas de cima para baixo.
## A imagem é cercada de zeros, então as somas recortadas já saem certas; nas faixas
## e linhas de borda só mudam as constantes de divisão, tabeladas por coluna.
import simd, rowio

const
  Batch = 64
  Stride = 2048 + 128
  OutStride = 2048 + 32
  Left = 32
  PairsFrom = 3                       # a partir deste raio guarda somas de pares
  PairOff = (Batch + 2 * 5) * Stride  # plano dessas somas, paralelo ao das linhas

type
  Scale = object                      # q = (((S + half) * mul) >> 16) >> s
    half, mul, post: uint16           # post = 2^(16-s)
  Lanes = object                      # constantes de uma faixa: pares e ímpares
    half, mul, post: array[32, uint16]

proc scaleFor(n: int): Scale =
  var s = 0
  while ((1 shl (17 + s)) + n - 1) div n < 65536: inc s
  Scale(half: uint16(n shr 1), mul: uint16(((1 shl (16 + s)) + n - 1) div n),
        post: uint16(1 shl (16 - s)))

proc strip[R: static int, Full: static bool](src, dst: Bytes, hist: Bytes, k: ptr Lanes, kstep, n: int) {.noinline.} =
  ## src = linha y-R da primeira saída. Full: janela inteira, constantes únicas;
  ## senão k aponta as constantes da linha e avança kstep bytes a cada uma.
  const N = (2 * R + 1) * (2 * R + 1)
  let
    ones = set1x8(cchar(1))
    even = set1x16(0xFF)
    hiByte = set1x16(shiftHighByte)
  template horizontal(e, o: untyped, p: Bytes) =
    ## Somas de 2R+1 pixels centradas nas colunas pares (e) e ímpares (o);
    ## o(x+1) = e(x) + pixel(x+R+1) - pixel(x-R).
    when R < PairsFrom:
      var e = maddubs(load(p +! -R), ones)
      unroll(i, 1, R - 1): e = add16(e, maddubs(load(p +! (2 * i - R)), ones))
    else:
      # o par mais à direita é novo; os demais já foram guardados, uma palavra atrás
      # cada um, por esta faixa ou pela anterior
      var e = maddubs(load(p +! (R - 2)), ones)
      store(p +! PairOff, e)
      unroll(i, 1, R - 1): e = add16(e, load(p +! (PairOff - 2 * i)))
    when (R and 1) == 1:
      e = add16(e, mulhi16u(hiByte, load(p +! (R - 1))))
      let o = sub16(add16(e, even and load(p +! (R + 1))), mulhi16u(hiByte, load(p +! (-R - 1))))
    else:
      e = add16(e, even and load(p +! R))
      let o = sub16(add16(e, mulhi16u(hiByte, load(p +! R))), even and load(p +! -R))
  template divide(se, so: M256i): M256i =
    when Full and R == 1:
      mulhrs16(se, m) or sll16(mulhrs16(so, m), 8)
    elif Full:
      srlv16(mulhi16u(se, m), cnt) or sll16(srlv16(mulhi16u(so, m), cnt), 8)
    else:
      let qe = mulhi16u(mulhi16u(add16(se, load(k)), load(k +! 64)), load(k +! 128))
      let qo = mulhi16u(mulhi16u(add16(so, load(k +! 32)), load(k +! 96)), load(k +! 160))
      k = k +! kstep
      qe or sll16(qo, 8)
  when Full:
    let m = set1x16(when R == 1: cshort(3641) else: cast[cshort](k.mul[0]))
    when R > 1:
      var shift = 16
      while (1 shl (16 - shift)) != int(k.post[0]): dec shift
      let cnt = cvtsi32(cint(shift))
  var k = cast[Bytes](k)
  var p = src
  var d = dst
  var left = n
  when R == 1:
    horizontal(e0, o0, p)
    horizontal(e1, o1, p +! Stride)
    var (te, to, le, lo) = (add16(e0, e1), add16(o0, o1), e1, o1)
    p = p +! (2 * Stride)
    template row(j: static int) =
      horizontal(e, o, p +! (j * Stride))
      let se = add16(te, e)
      let so = add16(to, o)
      te = add16(le, e)
      to = add16(lo, o)
      le = e
      lo = o
      store(d +! (j * OutStride), divide(se, so))
  else:
    var h = hist
    # soma inicial já com o meio divisor (só no caso Full, onde ele é único)
    var se = set1x16(when Full: cshort(N div 2) else: 0)
    var so = se
    let zero = zero256()
    store(h, zero)
    store(h +! 32, zero)
    unroll(i, 0, 2 * R - 1):
      horizontal(e, o, p +! (i * Stride))
      store(h +! ((i + 1) * 64), e)
      store(h +! ((i + 1) * 64 + 32), o)
      se = add16(se, e)
      so = add16(so, o)
    p = p +! (2 * R * Stride)
    template row(j: static int) =
      horizontal(e, o, p +! (j * Stride))
      store(h +! ((j + 2 * R + 1) * 64), e)
      store(h +! ((j + 2 * R + 1) * 64 + 32), o)
      se = sub16(add16(se, e), load(h +! (j * 64)))
      so = sub16(add16(so, o), load(h +! (j * 64 + 32)))
      store(d +! (j * OutStride), divide(se, so))
  while left >= 4:
    unroll(j, 0, 3): row(j)
    p = p +! (4 * Stride)
    d = d +! (4 * OutStride)
    when R > 1: h = h +! 256
    left -= 4
  while left > 0:
    row(0)
    p = p +! Stride
    d = d +! OutStride
    when R > 1: h = h +! 64
    dec left

proc fill[R: static int](l: var Lanes, scales: openArray[Scale], x0, w, rows: int) =
  const Full = 2 * R + 1
  for i in 0..31:
    let x = x0 + i
    let cols = if x < w: min(x + R, w - 1) - max(x - R, 0) + 1 else: Full
    let j = ((i and 1) shl 4) + (i shr 1)
    l.half[j] = scales[rows * cols].half
    l.mul[j] = scales[rows * cols].mul
    l.post[j] = scales[rows * cols].post

proc smallMeanImpl[R: static int](w, h: int) =
  const
    Full = 2 * R + 1
    RowsSize = if R < PairsFrom: (Batch + 2 * R) * Stride else: 2 * PairOff
    HistOff = RowsSize + Batch * OutStride
    Size = HistOff + (Batch + 2 * R + 1) * 64
  let
    mem = cast[Bytes](mapMem(Size))
    dst = mem +! RowsSize
    strips = (w + 31) shr 5
    inner = (w - R) shr 5                 # faixas 1..<inner não tocam as laterais
  template row(i: int): Bytes = mem +! (i * Stride + Left)
  var scales: array[Full * Full + 1, Scale]
  for a in R + 1..Full:
    for b in a..Full: scales[a * b] = scaleFor(a * b)

  # Constantes por nº de linhas presentes (R+1..2R+1) e por faixa: primeira, meio,
  # penúltima (se o recorte direito a alcança) e última.
  var table {.noinit.}: array[R + 1, array[4, Lanes]]
  for i in 0..R:
    let rows = R + 1 + i
    fill[R](table[i][0], scales, 0, w, rows)
    if strips > 1: fill[R](table[i][3], scales, (strips - 1) * 32, w, rows)
    if strips > 2:
      let c = scales[rows * Full]
      for j in 0..1:
        store(addr table[i][1].half[16 * j], set1x16(cast[cshort](c.half)))
        store(addr table[i][1].mul[16 * j], set1x16(cast[cshort](c.mul)))
        store(addr table[i][1].post[16 * j], set1x16(cast[cshort](c.post)))
      if inner < strips - 1: fill[R](table[i][2], scales, (strips - 2) * 32, w, rows)
  template run(src, dst: Bytes, rows, dir, n: int) =
    let step = dir * sizeof(table[0])
    for s in 0..<strips:
      let (a, b, hist) = (src +! (s * 32), dst +! (s * 32), mem +! HistOff)
      let kind = if s == 0: 0 elif s == strips - 1: 3 elif s < inner: 1 else: 2
      let k = addr table[rows - R - 1][kind]
      if kind == 1 and dir == 0: strip[R, true](a, b, hist, k, 0, n)
      else: strip[R, false](a, b, hist, k, step, n)

  # row(0..2R) = linhas y-R..y+R; antes da primeira e depois da última há zeros
  readRows(row(R), Stride, w, R)
  var have = R
  var y = 0
  while y < h:
    let n = min(Batch, h - y)
    let got = min(n, h - have)
    readRows(row(2 * R), Stride, w, got)
    have += got
    for i in got..<n: zeroRow(row(2 * R + i), w)
    when R >= PairsFrom:                 # pares à esquerda da primeira faixa
      for i in 0..<n + 2 * R:
        store(row(i) +! (PairOff - 32), maddubs(load(row(i) +! (R - 34)), set1x8(cchar(1))))
    var j = 0
    while j < n:
      let yy = y + j
      var m = n - j
      if yy < R:                         # topo: janelas crescendo
        m = min(m, R - yy)
        run(row(j), dst +! (j * OutStride), R + 1 + yy, 1, m)
      elif yy >= h - R:                  # base: janelas encolhendo
        run(row(j), dst +! (j * OutStride), h - yy + R, -1, m)
      else:
        m = min(m, h - R - yy)
        run(row(j), dst +! (j * OutStride), Full, 0, m)
      j += m
    writeRows(dst, OutStride, w, n)
    y += n
    if y < h:
      for i in 0..<2 * R: copyRow(row(i), row(n + i), w)
  unmapMem(mem, Size)

proc smallMean*(w, h, r: int) =
  ## Exige w, h > 2r (toda janela tem ao menos (r+1)^2 pixels).
  case r
  of 1: smallMeanImpl[1](w, h)
  of 2: smallMeanImpl[2](w, h)
  of 3: smallMeanImpl[3](w, h)
  of 4: smallMeanImpl[4](w, h)
  else: smallMeanImpl[5](w, h)
