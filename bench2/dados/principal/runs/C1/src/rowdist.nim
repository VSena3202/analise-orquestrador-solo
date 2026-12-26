## Distância horizontal até o zero mais próximo da própria linha, 32 linhas por vez.
import simd

# Mantém os ponteiros de linha em registradores em vez de recalculá-los de memória.
{.localPassC: "-fno-ivopts -fno-tree-slsr".}

const BlockRows* = 32

proc horizontal*(blk: Bytes, stride, w: int, tmp: Bytes, idx: array[4, M256i]) =
  let
    shuf = transposeIdx()
    one = set8(1)
    z = zero()
    idx = [idx[0], idx[1], idx[2], idx[3]]
  var cur = set8(255)
  var t = tmp
  var x = 0
  while x < w:
    let base = blk +! x
    template quad(q: static int) =
      block:
        var c0 {.noinit.}, c1 {.noinit.}, c2 {.noinit.}, c3 {.noinit.}: M256i
        gather4Cols(base +! q, idx, shuf, c0, c1, c2, c3)
        template step(c: M256i, k: static int) =
          cur = andnot(cmpeq8(c, z), adds8(cur, one))
          store(t +! (q + k) * 32, cur)
        step(c0, 0)
        step(c1, 1)
        step(c2, 2)
        step(c3, 3)
    quad(0)
    quad(4)
    quad(8)
    quad(12)
    t = t +! 512
    x += 16
  let ones = set8(255)
  var wr = roundUp(w, 16)
  for c in w ..< wr: store(tmp +! c * 32, ones)
  cur = ones
  let s3 = stride * 3
  let s4 = stride * 4
  while wr > 0:
    wr -= 16
    let q = tmp +! wr * 32
    var s {.noinit.}: array[16, M256i]
    template back(k: static int) =
      cur = min8(adds8(cur, one), load(q +! k * 32))
      s[k] = cur
    back(15); back(14); back(13); back(12)
    back(11); back(10); back(9); back(8)
    back(7); back(6); back(5); back(4)
    back(3); back(2); back(1); back(0)
    var lo = blk +! wr
    var hi = lo +! 16 * stride
    template put(k: static int, v: M256i) =
      const m = k and 3
      when m == 3:
        store128(lo +! s3, low128(v))
        store128(hi +! s3, extract128(v, 1))
        lo = lo +! s4
        hi = hi +! s4
      else:
        store128(lo +! m * stride, low128(v))
        store128(hi +! m * stride, extract128(v, 1))
    transpose16x32(s, put)
