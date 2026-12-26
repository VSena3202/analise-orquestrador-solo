## Operação 3: contorno de Sobel, borda replicada.
##
## Com z(x,y) = soma do bloco 2x2 que começa em (x,y), vale
##   |Gx|+|Gy| = 2*max(|z(x,y)-z(x-1,y-1)|, |z(x,y-1)-z(x-1,y)|).
## z é calculado já dobrado, em 16 bits, e a saturação vem do empacotamento.
import simd, sysio
{.push raises: [].}

const
  Chunk = 124
  interleave: array[32, uint8] = [
    0'u8, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15,
    0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15]

template pairs(p: P8, off: int): V = maddubs(load(p, off), set8(2))

proc strip(src, dst: P8, ss, ds, rows: int) =
  ## Faixa de 32 colunas; src aponta para a linha anterior à primeira saída.
  var
    e = pairs(src, 0)
    f = pairs(src, -1)
    g = pairs(src, 1)
    p = src +! ss
    d = dst
  template advance(off: int, ze, zf, zg: untyped) =
    let
      ne = pairs(p, off)
      nf = pairs(p, off - 1)
      ng = pairs(p, off + 1)
      ze = add16(ne, e)
      zf = add16(nf, f)
      zg = add16(ng, g)
    e = ne; f = nf; g = ng
  var pe, pf, pg: V
  block:
    advance(0, ze, zf, zg)
    pe = ze; pf = zf; pg = zg
  p = p +! ss
  template row(off, doff: int) =
    block:
      advance(off, ze, zf, zg)
      let
        even = max16(abs16(sub16(ze, pf)), abs16(sub16(zf, pe)))
        odd = max16(abs16(sub16(zg, pe)), abs16(sub16(ze, pg)))
      store(d, doff, shuf8(packus16(even, odd), loadC(interleave)))
      pe = ze; pf = zf; pg = zg
  var n = rows
  while n >= 4:
    row(0, 0)
    row(ss, ds)
    row(2 * ss, 2 * ds)
    p = p +! 2 * ss
    d = d +! 2 * ds
    row(ss, ds)
    p = p +! 2 * ss
    d = d +! 2 * ds
    n -= 4
  while n > 0:
    row(0, 0)
    p = p +! ss
    d = d +! ds
    dec n

proc sobel*(w, h: int) =
  let
    ss = w + 34   # 1 pixel replicado de cada lado e folga para cópias de 32 bytes
    cap = min(h, Chunk)
    inLen = roundUp((cap + 2) * ss + 96, 64)
    area = workArea(inLen + cap * w + 64)
    src = area +! 32
    dst = area +! inLen
  template line(i: int): P8 = src +! i * ss
  # linha i do buffer = linha y0-1+i da imagem
  proc extend(p: P8, w: int) {.inline.} =
    p[-1] = p[0]
    p[w] = p[w - 1]
  readRows(line(1), ss, w, 1)
  extend(line(1), w)
  copyRow(line(0) +! -1, line(1) +! -1, w + 2)
  var y = 0
  while y < h:
    let
      rows = min(h - y, cap)
      fresh = min(rows, h - y - 1)
    if fresh > 0:
      readRows(line(2), ss, w, fresh)
      for i in 2 .. fresh + 1: extend(line(i), w)
    if fresh < rows:
      copyRow(line(rows + 1) +! -1, line(rows) +! -1, w + 2)
    # Da direita para a esquerda: o excesso de cada faixa é reescrito depois.
    var x = (w - 1) and not 31
    while x >= 0:
      strip(src +! x, dst +! x, ss, w, rows)
      x -= 32
    writeRows(dst, w, w, rows)
    y += rows
    if y < h:
      for i in 0 .. 1:
        copyRow(line(i) +! -1, line(rows + i) +! -1, w + 2)
{.pop.}
