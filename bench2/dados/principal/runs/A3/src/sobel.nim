## Operação 3: Sobel com borda replicada.
##
## Com E(x,y) = soma do bloco 2x2 que começa em (x,y), vale
##   Gx+Gy = 2*(E(x,y) - E(x-1,y-1))   e   Gx-Gy = 2*(E(x,y-1) - E(x-1,y)),
## e |Gx|+|Gy| = max(|Gx+Gy|, |Gx-Gy|). Cada soma 2x2 é reaproveitada quatro vezes.
import simd, rowio

const
  Batch = 64
  Stride = 2048 + 96        # 32 bytes à esquerda, folga à direita
  BufSize = (Batch + 2) * Stride + 2 * Batch * Stride + Stride

proc strips(src, dst, eo: Bytes, w, n: int) {.noinline.} =
  ## src = linha y-1 da primeira saída; gera n linhas em dst.
  let twos = set1x8(cchar(2))     # somas já dobradas; packus satura em 255
  let mix = bytes16x2([0'u8, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15])
  var x = 0
  while x < w:
    var
      s = src +! x
      d = dst +! x
      e = eo +! x
      qe = maddubs(load(s +! Stride), twos)
      qo = maddubs(load(s +! (Stride + 1)), twos)
      ee = add16(maddubs(load(s), twos), qe)
      oo = add16(maddubs(load(s +! 1), twos), qo)
    store(e, oo)
    template row(j: static int) =
      let
        ne = maddubs(load(s +! ((j + 2) * Stride)), twos)
        no = maddubs(load(s +! ((j + 2) * Stride + 1)), twos)
        be = add16(ne, qe)
        bo = add16(no, qo)
      store(e +! ((j + 1) * Stride), bo)
      let
        o1 = abs16(sub16(bo, ee))
        o2 = abs16(sub16(oo, be))
        e1 = abs16(sub16(be, load(e +! (j * Stride - 2))))
        e2 = abs16(sub16(ee, load(e +! ((j + 1) * Stride - 2))))
        p = packus16(max16(e1, e2), max16(o1, o2))
      store(d +! (j * Stride), shuffle8(p, mix))
      qe = ne
      qo = no
      ee = be
      oo = bo
    var k = n
    while k >= 16:
      unroll(j, 0, 15): row(j)
      s = s +! (16 * Stride)
      d = d +! (16 * Stride)
      e = e +! (16 * Stride)
      k -= 16
    if k >= 8:
      unroll(j, 0, 7): row(j)
      s = s +! (8 * Stride)
      d = d +! (8 * Stride)
      e = e +! (8 * Stride)
      k -= 8
    while k > 0:
      row(0)
      s = s +! Stride
      d = d +! Stride
      e = e +! Stride
      dec k
    x += 32

proc sobel*(w, h: int) =
  let mem = cast[Bytes](mapMem(BufSize))
  let
    rows = mem +! 32
    dst = mem +! ((Batch + 2) * Stride)
    eo = dst +! (Batch * Stride + 32)
  template pad(p: Bytes) =
    p[-1] = p[0]
    p[w] = p[w - 1]
  # rows[0], rows[1] = linhas y-1 e y; as novas entram a partir de rows[2].
  readRows(rows +! Stride, Stride, w, 1)
  pad(rows +! Stride)
  copyRow(rows +! -1, rows +! (Stride - 1), w + 2)
  var y = 0
  while y < h:
    let n = min(Batch, h - y)
    let got = min(n, h - 1 - y)
    var p = rows +! (2 * Stride)
    readRows(p, Stride, w, got)
    for i in 0..<got:
      pad(p)
      p = p +! Stride
    if got < n: copyRow(p +! -1, p +! (-1 - Stride), w + 2)
    # 2*E(-1, .) com a coluna replicada
    p = rows
    var e = eo
    var above = int(p[0])
    for i in 0..n:
      p = p +! Stride
      let cur = int(p[0])
      cast[ptr uint16](e +! -2)[] = uint16(4 * (above + cur))
      above = cur
      e = e +! Stride
    strips(rows, dst, eo, w, n)
    writeRows(dst, Stride, w, n)
    y += n
    if y < h: copyRow(rows +! -1, rows +! (n * Stride - 1), 2 * Stride)
  unmapMem(mem, BufSize)
