## Operação 3: |Gx|+|Gy| de Sobel com borda replicada.
##
## Com Q(x,y) = soma do bloco 2x2 com canto superior esquerdo em (x,y), vale
##   Gx+Gy = 2(Q(x,y) - Q(x-1,y-1))   e   Gx-Gy = 2(Q(x,y-1) - Q(x-1,y)),
## e |Gx|+|Gy| = max(|Gx+Gy|, |Gx-Gy|). Os Q já são guardados multiplicados por 2.
## Colunas pares e ímpares ficam em vetores separados de 16 bits.
import simd, ioutil

const
  Fused = 8                  # linhas por passada
  Batch = 16                 # linhas por leitura
  Stride = 2048 + 64         # passo fixo das linhas: vira deslocamento constante no código
  Lane = 2048 + 128          # bytes por faixa temporária
  # Faixas: somas de pares (par/ímpar) da última linha, Q par anterior, Q ímpares internos
  OffRe = 0
  OffRo = Lane
  OffQe = 2 * Lane
  OffQo = 3 * Lane

proc rows(K: static int, src, dst: Bytes, w: int, tmp, qIn, qOut: Bytes, first: var int) =
  ## src aponta para a linha y+1; gera K linhas de saída a partir de y.
  ## first é o primeiro pixel da linha y (atualizado para a última linha lida).
  let two = set8(2)
  let m {.global.} = [0'u8, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15]
  let mix = bcast128(load128(unsafeAddr m))
  template lane(k: static int): Bytes =
    # lane(0): linha anterior; lane(K): faixa que sobrevive à passada
    when k == 0: qIn
    elif k == K: qOut
    else: tmp +! (OffQo + (k - 1) * Lane)
  template setLeft(k: static int) =
    let v = int((src +! k * Stride)[0])
    cast[ptr uint16](lane(k + 1) +! -2)[] = uint16(4 * (first + v))
    first = v
  setLeft(0)
  when K == Fused:
    setLeft(1); setLeft(2); setLeft(3)
    setLeft(4); setLeft(5); setLeft(6); setLeft(7)
  var x = 0
  while x < w:
    let p = src +! x
    let d = dst +! x
    var
      prevE = load(tmp +! (x + OffRe))
      prevO = load(tmp +! (x + OffRo))
      qpe = load(tmp +! (x + OffQe))
    template one(k: static int) =
      block:
        let
          line = p +! k * Stride
          curE = maddubs(load(line), two)
          curO = maddubs(load(line +! 1), two)
          qe = add16(curE, prevE)
          qo = add16(curO, prevO)
        store(lane(k + 1) +! x, qo)
        let
          s1e = abs16(sub16(qe, load(lane(k) +! (x - 2))))
          s2e = abs16(sub16(qpe, load(lane(k + 1) +! (x - 2))))
          s1o = abs16(sub16(qo, qpe))
          s2o = abs16(sub16(qe, load(lane(k) +! x)))
        store(d +! k * Stride, shuf8(packus16(max16(s1e, s2e), max16(s1o, s2o)), mix))
        prevE = curE
        prevO = curO
        qpe = qe
    one(0)
    when K == Fused:
      one(1); one(2); one(3)
      one(4); one(5); one(6); one(7)
    store(tmp +! (x + OffRe), prevE)
    store(tmp +! (x + OffRo), prevO)
    store(tmp +! (x + OffQe), qpe)
    x += 32

proc sobelFrame*(w, h: int) =
  let
    mem = scratch(2 * Batch * Stride + 12 * Lane + 64)
    src = mem
    dst = mem +! Batch * Stride
    tmp = dst +! (Batch * Stride + 32)
    two = set8(2)
  var
    qIn = tmp +! 10 * Lane
    qOut = tmp +! 11 * Lane
  readExact(src, w)
  src[w] = src[w - 1]
  var first = int(src[0])
  var x = 0
  while x < w:                       # linha -1 = linha 0, logo Q(-1) = 2 * somas
    let e = maddubs(load(src +! x), two)
    let o = maddubs(load(src +! (x + 1)), two)
    store(tmp +! (x + OffRe), e)
    store(tmp +! (x + OffRo), o)
    store(tmp +! (x + OffQe), add16(e, e))
    store(qIn +! x, add16(o, o))
    x += 32
  cast[ptr uint16](qIn +! -2)[] = uint16(8 * first)
  var
    left = h - 1
    last = src
  while left > 0:
    let n = min(left, Batch)
    readRows(src, Stride, w, n)
    for i in 0 ..< n:
      let line = src +! i * Stride
      line[w] = line[w - 1]
    var i = 0
    while i + Fused <= n:
      rows(Fused, src +! i * Stride, dst +! i * Stride, w, tmp, qIn, qOut, first)
      swap(qIn, qOut)
      i += Fused
    while i < n:
      rows(1, src +! i * Stride, dst +! i * Stride, w, tmp, qIn, qOut, first)
      swap(qIn, qOut)
      inc i
    writeRows(dst, Stride, w, n)
    last = src +! (n - 1) * Stride
    left -= n
  rows(1, last, dst, w, tmp, qIn, qOut, first)
  writeAll(dst, w)
