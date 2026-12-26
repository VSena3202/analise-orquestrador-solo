## Operação 3: |Gx|+|Gy| de Sobel, borda replicada.
##
## Com Z(x,y) = soma do bloco 2×2 de canto superior esquerdo (x,y) vale
##   |Gx|+|Gy| = 2·max(|Z(x,y) - Z(x-1,y-1)|, |Z(x,y-1) - Z(x-1,y)|),
## pois |p|+|q| = max(|p+q|, |p-q|) e todos os coeficientes de Gx±Gy são 0 ou ±2.
## O fator 2 entra nos pesos da soma horizontal e a saturação sai do packus.
## A saída da linha y-1 sobrescreve a linha y do buffer, já consumida.
import simd, rowio

const
  Stride = 2048 + 64
  Batch = 16
  Group = 8                # linhas por passada
  ZLine = 2048 + 128       # 1024 somas u16 e folga

proc run[n: static int](p, hist, zo, zoPrev, W: int) {.noinline.} =
  ## Consome n linhas em p. hist guarda P e Z(par) da última linha vista;
  ## zoPrev guarda Z(ímpar) dela; zo recebe Z(ímpar) das n linhas.
  ## n = 0 representa a linha replicada abaixo da última.
  let two = set8(2)
  let order = rep16([0'u8, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15])
  var x = 0
  while x < W:
    var pe = ld(hist + 3 * x)
    var po = ld(hist + 3 * x + 32)
    var ze = ld(hist + 3 * x + 64)
    var zq = ld(zoPrev + x)
    var zl = ld(zoPrev + x - 2)
    template row(e, o: V; dst, zline: int) =
      let
        ne = e
        no = o
        ce = add16(ne, pe)
        co = add16(no, po)
      pe = ne
      po = no
      st(zline + x, co)
      let
        cl = ld(zline + x - 2)
        even = max16(abs16(sub16(ce, zl)), abs16(sub16(ze, cl)))
        odd = max16(abs16(sub16(co, ze)), abs16(sub16(zq, ce)))
      st(dst + x, shuf8(packus16(even, odd), order))
      ze = ce
      zq = co
      zl = cl
    template src(j: int) =
      row(maddubs(ld(p + j * Stride + x), two), maddubs(ld(p + j * Stride + x + 1), two),
          p + j * Stride, zo + j * ZLine)
    when n == 0: row(pe, po, p, zo)
    else:
      src(0)
      when n >= 2: src(1)
      when n >= 4:
        src(2)
        src(3)
      when n >= 8:
        src(4)
        src(5)
        src(6)
        src(7)
      st(hist + 3 * x, pe)
      st(hist + 3 * x + 32, po)
      st(hist + 3 * x + 64, ze)
    x += 32

proc sobel*(W, H: int) =
  let hist = scratch()
  let rows = hist + 3 * 2048 + 64 + 64
  var zoA = rows + Batch * Stride + 64
  var zoB = zoA + Group * ZLine
  var prev = zoB                      # Z(ímpar) da última linha vista
  let two = set8(2)
  readRows(rows, Stride, W, 1)
  p8(rows + W) = p8(rows + W - 1)
  var x = 0
  while x < W:
    let e = maddubs(ld(rows + x), two)
    let o = maddubs(ld(rows + x + 1), two)
    st(hist + 3 * x, e)
    st(hist + 3 * x + 32, o)
    st(hist + 3 * x + 64, add16(e, e))
    st(prev + x, add16(o, o))
    x += 32
  var head = int(p8(rows))
  p16(prev - 2) = uint16(8 * head)

  template edge(p, zline: int) =
    # Z na coluna -1 (coluna 0 replicada) e réplica da última coluna.
    let h = int(p8(p))
    p16(zline - 2) = uint16(4 * (h + head))
    head = h
    p8(p + W) = p8(p + W - 1)

  # Dois conjuntos de linhas Z(ímpar) alternados: a anterior nunca é sobrescrita
  # enquanto ainda é lida.
  template other(): int = (if prev >= zoB: zoA else: zoB)

  var y = 1
  while y < H:
    let m = min(Batch, H - y)
    readRows(rows, Stride, W, m)
    var i = 0
    while i < m:
      let p = rows + i * Stride
      let zo = other()
      template pass(n: static int) =
        for j in 0 ..< n: edge(p + j * Stride, zo + j * ZLine)
        run[n](p, hist, zo, prev, W)
        prev = zo + (n - 1) * ZLine
        i += n
      if m - i >= 8: pass(8)
      elif m - i >= 4: pass(4)
      elif m - i >= 2: pass(2)
      else: pass(1)
    writeRows(rows, Stride, W, m)
    y += m
  let zo = other()
  p16(zo - 2) = uint16(8 * head)
  run[0](rows, hist, zo, prev, W)
  writeAll(rows, W)
