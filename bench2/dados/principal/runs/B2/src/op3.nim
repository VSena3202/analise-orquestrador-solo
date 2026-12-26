## Sobel 3x3, out = min(255, |Gx|+|Gy|), edges replicated.
##
## With rows a (above), b, c (below) and columns x-1, x, x+1 = 0, 1, 2:
##   |Gx|+|Gy| = 2*max(|t1|, |t2|)
##   t1 = (b2-b0) + (c1+c2) - (a0+a1),  t2 = (b2-b0) + (a1+a2) - (c0+c1)
## Both are differences of 2x2 box sums. Per pair of adjacent rows, X[i] is the
## box sum at column 2i and V[i] the one at column 2i+1. With (X,V) of rows b+c
## and (U,Y) of rows a+b:
##   even x=2i:  t1 = X[i] - Y[i-1],  t2 = U[i] - V[i-1]
##   odd  x=2i+1: t1 = V[i] - U[i],   t2 = Y[i] - X[i]
## X and V come from the u16 pair sums E[i] = p[2i]+p[2i+1] and
## O[i] = p[2i+1]+p[2i+2] of rows b and c. E, O and X/U are updated in place;
## V and Y alternate between two buffers (Y[i-1] must survive).
##
## Raw rows are read into slots 1..n; each output row overwrites its own raw
## slot. The last row of a chunk stays pending (as sums only) and is emitted
## into slot 0 during the next chunk.
import frameio, simd

const
  ChunkBytes = 65536
  SumStride = 2048 + 64       # fixed, so one base register addresses all sums
  OffO = SumStride            # from the base: E at 0, then O, X, V0, V1
  OffX = 2 * SumStride
  OffV = 3 * SumStride

proc firstRow(c, e, o, x, y: ptr uint8; n: int) {.noinline.} =
  ## State for rows a = b = row 0.
  let ones = set1_epi8(1)
  var i = 0
  while i < n:
    let cE = maddubs_epi16(loadu(c + i), ones)
    let cO = maddubs_epi16(loadu(c + (i + 1)), ones)
    storeu(e + i, cE)
    storeu(o + i, cO)
    storeu(x + i, add_epi16(cE, cE))
    storeu(y + i, add_epi16(cO, cO))
    i += 32

proc kernel(c, dst, e, y, v: ptr uint8; n, stride, count, left: int): int {.noinline.} =
  ## For `count` consecutive rows c: takes in row c and writes the output of
  ## the row b above it to dst. `left` is 2*p[0] of row b (O_b[-1]); the value
  ## for the last c is returned.
  let ones = set1_epi8(1)
  let inter = setr_epi8(0,8,1,9,2,10,3,11,4,12,5,13,6,14,7,15,
                        0,8,1,9,2,10,3,11,4,12,5,13,6,14,7,15)
  var c = c
  var dst = dst
  var y = y
  var v = v
  var left = left
  template step(j: int) =
    block:
      let cE = maddubs_epi16(loadu(c + j), ones)
      let cO = maddubs_epi16(loadu(c + (j + 1)), ones)
      let vX = add_epi16(cE, loadu(e + j))
      let vV = add_epi16(cO, loadu(e + (j + OffO)))
      let vU = loadu(e + (j + OffX))
      storeu(e + j, cE)
      storeu(e + (j + OffO), cO)
      storeu(e + (j + OffX), vX)
      storeu(v + j, vV)
      let t1e = sub_epi16(vX, loadu(y + (j - 2)))
      let t2e = sub_epi16(vU, loadu(v + (j - 2)))
      let t1o = sub_epi16(vV, vU)
      let t2o = sub_epi16(vX, loadu(y + j))     # negated: only |t2o| is used
      let me = max_epi16(abs_epi16(t1e), abs_epi16(t2e))
      let mo = max_epi16(abs_epi16(t1o), abs_epi16(t2o))
      let m = shuffle_epi8(packus_epi16(me, mo), inter)
      storeu(dst + j, adds_epu8(m, m))
  for row in 0 ..< count:
    let lc = 2 * int(c[])
    cast[ptr uint16](v + (-2))[] = uint16(left + lc)
    left = lc
    var i = 0
    while i < n - 224:
      step(i)
      step(i + 32)
      step(i + 64)
      step(i + 96)
      step(i + 128)
      step(i + 160)
      step(i + 192)
      step(i + 224)
      i += 256
    while i < n:
      step(i)
      i += 32
    swap(y, v)
    c = c + stride
    dst = dst + stride
  left

proc op3*(w, h: int) =
  let wr = (w + 31) and not 31
  let stride = wr + 32            # 32 bytes before each row, for p[-1]
  let chunk = max(1, ChunkBytes div stride)
  let buf = arena((chunk + 1) * stride + 64 + 5 * SumStride)
  let rows = buf + 32
  let sums = buf + ((chunk + 1) * stride + 64 + 32)
  let e = sums
  var y = sums + OffV             # V of the previous row pair
  var v = sums + (OffV + SumStride)
  var left = 0                    # 2*p[0] of row b, that is O_b[-1]

  template edges(p: ptr uint8) =
    (p + (-1))[] = p[]
    (p + w)[] = (p + (w - 1))[]
  template setLeft(a: ptr uint8; val: int) =
    cast[ptr uint16](a + (-2))[] = uint16(val)
  template emit(c, dst: ptr uint8; count: int) =
    left = kernel(c, dst, e, y, v, wr, stride, count, left)
    if (count and 1) != 0: swap(y, v)

  var done = 0
  var n = 0
  while done < h:
    n = min(chunk, h - done)
    let slot1 = rows + stride
    readRows(slot1, stride, w, n)
    var p = slot1
    for k in 1 .. n:
      edges(p)
      p = p + stride
    var k = 1
    if done == 0:
      left = 2 * int(slot1[])
      setLeft(y, 2 * left)
      firstRow(slot1, e, e + OffO, e + OffX, y, wr)
      k = 2
    if k <= n:
      emit(rows + k * stride, rows + (k - 1) * stride, n - k + 1)
    if done == 0:
      writeRows(slot1, stride, w, n - 1)
    else:
      writeRows(rows, stride, w, n)
    done += n
  # last row: it is its own lower neighbour (its raw is still in slot n)
  emit(rows + n * stride, rows, 1)
  writeRows(rows, stride, w, 1)
