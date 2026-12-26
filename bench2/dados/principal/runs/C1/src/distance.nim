## Operação 5: distância Manhattan saturada, em fluxo.
##
## Blocos de 32 linhas são transpostos (32 linhas por vetor), a distância horizontal é
## propagada nos dois sentidos com 1 vetor por coluna e o resultado volta a ser linha a
## linha. Na vertical: uma passada para baixo, uma para cima dentro do bloco e, na saída,
## a contribuição dos 255 pixels abaixo, resumida pela primeira linha dos blocos seguintes.
import simd, ioutil, rowdist

{.localPassC: "-fno-ivopts -fno-tree-slsr".}

const
  B = BlockRows
  Ring = 9                  # blocos pendentes no pior caso: 8 * 32 >= 255 + 1

template strips(w: int, body: untyped) =
  ## Percorre a largura em faixas de 8 vetores e o resto em faixas de 1.
  var x {.inject.} = 0
  while x + 224 < w:
    block:
      const N {.inject.} = 8
      body
    x += 256
  while x < w:
    block:
      const N {.inject.} = 1
      body
    x += 32

template each(N: static int, op: untyped) =
  op(0)
  when N == 8:
    op(1); op(2); op(3); op(4); op(5); op(6); op(7)

template rowsOf4(N: static int, p: Bytes, stride, s3: int, op: untyped) =
  let
    p1 = p +! stride
    p2 = p +! 2 * stride
    p3 = p +! s3
  template r0(i: static int) = op(i, p +! i * 32)
  template r1(i: static int) = op(i, p1 +! i * 32)
  template r2(i: static int) = op(i, p2 +! i * 32)
  template r3(i: static int) = op(i, p3 +! i * 32)
  each(N, r0)
  each(N, r1)
  each(N, r2)
  each(N, r3)

template rowsOf4Up(N: static int, p: Bytes, stride, s3: int, op: untyped) =
  let
    p1 = p +! stride
    p2 = p +! 2 * stride
    p3 = p +! s3
  template r0(i: static int) = op(i, p +! i * 32)
  template r1(i: static int) = op(i, p1 +! i * 32)
  template r2(i: static int) = op(i, p2 +! i * 32)
  template r3(i: static int) = op(i, p3 +! i * 32)
  each(N, r3)
  each(N, r2)
  each(N, r1)
  each(N, r0)

proc sweepDown(blk: Bytes, stride, w: int, above: Bytes) =
  ## Acumula a partir de above (última linha do bloco anterior) e deixa na primeira linha
  ## também o que ela recebe das demais linhas do bloco, para servir de resumo.
  let
    one = set8(1)
    s3 = 3 * stride
    s4 = 4 * stride
  strips(w):
    var c {.noinit.}: array[N, M256i]
    let start = blk +! x
    var p = above +! x
    template ini(i: static int) = c[i] = load(p +! i * 32)
    each(N, ini)
    template relax(i: static int, q: Bytes) =
      c[i] = min8(adds8(c[i], one), load(q))
      store(q, c[i])
    p = start
    let stop = p +! B * stride
    while p != stop:
      rowsOf4(N, p, stride, s3, relax)
      p = p +! s4
    template climb(i: static int, q: Bytes) =
      c[i] = min8(adds8(c[i], one), load(q))
    while p != start:
      p = p +! -s4
      rowsOf4Up(N, p, stride, s3, climb)
    template summary(i: static int) = store(p +! i * 32, c[i])
    each(N, summary)

proc sweepUp(blk: Bytes, stride, w: int, below: Bytes) =
  ## Passada final de baixo para cima, a partir da linha logo abaixo do bloco.
  let
    one = set8(1)
    s3 = 3 * stride
    s4 = 4 * stride
  strips(w):
    var c {.noinit.}: array[N, M256i]
    template ini(i: static int) = c[i] = load(below +! (x + i * 32))
    each(N, ini)
    let start = blk +! x
    var p = start +! B * stride
    template relax(i: static int, q: Bytes) =
      c[i] = min8(adds8(c[i], one), load(q))
      store(q, c[i])
    while p != start:
      p = p +! -s4
      rowsOf4Up(N, p, stride, s3, relax)

proc allMax(p: Bytes, w: int): bool =
  ## Verdadeiro se os w bytes valem 255.
  var acc = set8(255)
  var x = 0
  while x < w:
    acc = acc and load(p +! x)
    x += 32
  movemask8(cmpeq8(acc, set8(255))) == -1

proc accumulate(acc, top: Bytes, w, dist: int) =
  ## acc = min(acc, top + dist)
  let d = set8(uint8(dist))
  var x = 0
  while x + 32 < w:
    store(acc +! x, min8(adds8(d, load(top +! x)), load(acc +! x)))
    store(acc +! (x + 32), min8(adds8(d, load(top +! (x + 32))), load(acc +! (x + 32))))
    x += 64
  if x < w: store(acc +! x, min8(adds8(d, load(top +! x)), load(acc +! x)))

proc settled(last, below: Bytes, w, unseen: int): bool =
  ## Nenhuma linha ainda não lida, a unseen linhas ou mais de last, pode reduzir o bloco.
  ## Basta olhar a última linha: subindo uma linha, valor e limite crescem no máximo juntos.
  let
    d = set8(uint8(unseen))
    one = set8(1)
  var acc = zero()
  var x = 0
  while x < w:
    acc = acc or subs8(min8(adds8(one, load(below +! x)), load(last +! x)), d)
    x += 32
  movemask8(cmpeq8(acc, zero())) == -1

proc distanceFrame*(w, h: int) =
  let
    stride = roundUp(w, 32)
    blocks = (h + B - 1) div B
    bsize = stride * B
    tmpSize = roundUp(w, 16) * 32
    tmp = scratch(tmpSize + bsize)
    rows = arena(2 * stride)
    above = rows                             # última linha do bloco anterior
    below = rows +! stride                   # contribuição já vista abaixo do bloco emitted
    ones = set8(255)
  var offs {.noinit.}: array[32, int32]
  for i in 0 ..< 32: offs[i] = int32(i * stride)
  let idx = gatherIndex(offs)
  # Os blocos pendentes ocupam memória sob demanda: o primeiro divide a memória auxiliar
  # com a transposta e os demais vêm de mapeamentos reaproveitados.
  var
    free {.noinit.}: array[Ring, Bytes]
    freeCount = 1
    data {.noinit.}: array[Ring, Bytes]      # nil: bloco só com 255, sem memória própria
    emitted = 0
    fresh = true                             # below ainda não reflete o bloco emitted
  resetChunks(bsize)
  free[0] = tmp +! tmpSize
  template take(): Bytes =
    if freeCount > 0:
      dec freeCount
      free[freeCount]
    else: newChunk()
  template give(p: Bytes) =
    free[freeCount] = p
    inc freeCount
  fill(above, stride, ones)
  for b in 0 ..< blocks:
    let blk = take()
    let n = min(B, h - b * B)
    if stride == w: readExact(blk, n * w)
    else: readRows(blk, stride, w, n)
    if n < B: fill(blk +! n * stride, (B - n) * stride, ones)
    horizontal(blk, stride, w, tmp, idx)
    sweepDown(blk, stride, w, above)
    if allMax(blk, w):
      data[b mod Ring] = nil
      give(blk)
      fill(above, stride, ones)
    else:
      data[b mod Ring] = blk
      let last = blk +! (B - 1) * stride
      var x = 0
      while x < w:
        store(above +! x, load(last +! x))
        x += 32
    # Um bloco sai assim que nada abaixo do que foi lido puder alterá-lo.
    while emitted <= b:
      if fresh:
        fill(below, stride, ones)
        for k in emitted + 1 .. b:
          let p = data[k mod Ring]
          if p != nil: accumulate(below, p, w, (k - emitted - 1) * B)
        fresh = false
      elif data[b mod Ring] != nil:
        accumulate(below, data[b mod Ring], w, (b - emitted - 1) * B)
      var e = data[emitted mod Ring]
      let unseen = (b - emitted) * B + 1
      if b < blocks - 1 and unseen < 255 and
          (e == nil or not settled(e +! (B - 1) * stride, below, w, unseen)): break
      if e == nil:
        e = take()
        fill(e, bsize, ones)
      sweepUp(e, stride, w, below)
      let m = min(B, h - emitted * B)
      if stride == w: writeAll(e, m * w)
      else: writeRows(e, stride, w, m)
      give(e)
      inc emitted
      fresh = true
