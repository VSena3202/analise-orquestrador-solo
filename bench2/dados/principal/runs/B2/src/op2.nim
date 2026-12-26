## Box mean over the (2r+1)^2 window clipped to the image, rounded half up:
## out = floor((sum + n div 2) / n), n = pixels of the window inside the image.
##
## Raw rows live in a ring (padding and out-of-image rows are zero). Three paths:
## * small r: u16 column sums C, window sum = 2r+1 unaligned adds.
## * medium r: per row D = new - old row, P = prefix sum of D mod 2^16,
##   window sums V (u16, rounding bias included) += P[x+r] - P[x-r-1].
## * large r (and 1-pixel-wide/high images): same with 32-bit V, split in even
##   and odd columns, and a float32 reciprocal.
##
## Exactness:
## * mulhrs (r=1, n in {4,6,9}) and mulhi+mulhi (n = a*b, 2<=a,b<=15) constants
##   were checked for every sum 0..255n.
## * float: V <= 255n + n div 2 < 2^22 is exact; rc = (1/n rounded) + 1 ulp is
##   >= 1/n, so multiples of n cannot fall below the integer, and
##   (k - 1/n)(1 + 2.4e-7) < k for k <= 255, n <= 16129, so floor is exact.
import std/bitops
import frameio, simd

# Keep gcc from rebalancing the long add chains of kSmall: that turns memory
# operands into separate loads.
{.localPassC: "-fno-tree-reassoc".}

const
  SmallMax = 6       # largest r using column sums
  MediumMax = 7      # largest r with n <= 225 (u16 window sums)
  Chunk = 8          # input rows per read
  OutRows = 16
  PPad = 128         # bytes left of P[0] and of C[0]

# Not a const: gcc would rewrite the multiply by 0x00010001 as shift + add.
var pairPrefix = 0x00010001'i32

type
  U16s = ptr UncheckedArray[uint16]
  I32s = ptr UncheckedArray[int32]

template u16s(p: ptr uint8): U16s = cast[U16s](p)

template pack32(dst: ptr uint8; q0, q1: M256i) =
  storeu(dst, permute4x64_epi64(packus_epi16(q0, q1), 0xD8))

# ---- small r ----

proc kSmall[R: static int](newp, oldp, outp, c, kp, hp, mp: ptr uint8; w: int) =
  template update(at: int) =
    let cc = c + 2 * (at)
    storeu(cc, add_epi16(loadu(cc), sub_epi16(
      cvtepu8_epi16(mm_loadu(newp + (at))), cvtepu8_epi16(mm_loadu(oldp + (at))))))
  template quot(at: int): M256i =
    block:
      let base = c + 2 * (at)
      var s = loadu(base + static(-2 * R))
      for j in static(1 - R) .. static(R):
        s = add_epi16(s, loadu(base + 2 * j))
      when R == 1:
        mulhrs_epi16(s, loadu(kp + 2 * (at)))
      else:
        mulhi_epu16(mulhi_epu16(add_epi16(s, loadu(hp + 2 * (at))),
                                loadu(kp + 2 * (at))), loadu(mp + 2 * (at)))
  template emit32(at: int) =
    update(at + 32)
    update(at + 48)
    let q0 = quot(at)
    let q1 = quot(at + 16)
    pack32(outp + (at), q0, q1)
  update(0)
  update(16)
  var x = 0
  while x + 32 < w:
    emit32(x)
    emit32(x + 32)
    x += 64
  if x < w:
    emit32(x)

# ---- medium and large r: prefix of the row differences, then window sums ----

proc kFar[Wide, Vary: static bool](newp, oldp, p, v, ta, mp, dh, outp: ptr uint8;
                                   r, w: int) =
  ## The prefix pass runs `lead` >= r columns ahead of the window sums.
  let
    pm = set1_epi16(cast[int16](0xFF01'u16))   # bytes +1, -1
    twice = set1_epi32(pairPrefix)
    ones = set1_epi32(1)
    last = set1_epi16(0x0F0E)                  # word 7 of each lane
    z = -128'i8
    # word 1 of each quad into its words 2, 3; word 3 of each lane into 4..7
    m1 = setr_epi8(z,z,z,z,2,3,2,3, z,z,z,z,10,11,10,11,
                   z,z,z,z,2,3,2,3, z,z,z,z,10,11,10,11)
    m2 = setr_epi8(z,z,z,z,z,z,z,z,6,7,6,7,6,7,6,7,
                   z,z,z,z,z,z,z,z,6,7,6,7,6,7,6,7)
  let hi = p + 2 * r
  let lo = p + (-2 * r - 2)
  var carry = setzero()

  template prefix(at: int) =
    block:
      let nv = loadu(newp + (at))
      let ov = loadu(oldp + (at))
      # lanes: a = columns 0-7 | 16-23, b = columns 8-15 | 24-31
      var a = mullo_epi32(maddubs_epi16(unpacklo_epi8(nv, ov), pm), twice)
      var b = mullo_epi32(maddubs_epi16(unpackhi_epi8(nv, ov), pm), twice)
      a = add_epi16(a, shuffle_epi8(a, m1))
      b = add_epi16(b, shuffle_epi8(b, m1))
      a = add_epi16(a, shuffle_epi8(a, m2))
      b = add_epi16(b, shuffle_epi8(b, m2))
      b = add_epi16(b, shuffle_epi8(a, last))
      let dst = p + 2 * (at)
      storeu(dst, add_epi16(permute2x128_si256(a, b, 0x20), carry))
      let mid = broadcastw_epi16(mm_loadu(dst + 30))
      storeu(dst + 32, add_epi16(permute2x128_si256(a, b, 0x31), mid))
      carry = broadcastw_epi16(mm_loadu(dst + 62))

  template quot(at: int): M256i =
    block:
      let d = sub_epi16(loadu(hi + 2 * (at)), loadu(lo + 2 * (at)))
      when Wide:
        let vp = v + 4 * (at)
        var e = add_epi32(madd_epi16(d, ones), loadu(vp))
        var o = add_epi32(srai_epi32(d, 16), loadu(vp + 32))
        when Vary:
          e = add_epi32(e, loadu(dh + 4 * (at)))
          o = add_epi32(o, loadu(dh + (4 * (at) + 32)))
        storeu(vp, e)
        storeu(vp + 32, o)
        let qe = cvttps_epi32(mul_ps(cvtepi32_ps(e), loadu_ps(ta + 4 * (at))))
        # odd columns are scaled by 2^16: the quotient lands in the high word
        let qo = cvttps_epi32(mul_ps(cvtepi32_ps(o),
                                     loadu_ps(ta + (4 * (at) + 32))))
        blend_epi16(qe, qo, 0xAA)
      else:
        let vp = v + 2 * (at)
        var s = add_epi16(d, loadu(vp))
        when Vary:
          s = add_epi16(s, loadu(dh + 2 * (at)))
        storeu(vp, s)
        mulhi_epu16(mulhi_epu16(s, loadu(ta + 2 * (at))), loadu(mp + 2 * (at)))

  template emit32(at: int) =
    let q0 = quot(at)
    let q1 = quot(at + 16)
    pack32(outp + (at), q0, q1)

  let lead = (r + 31) and not 31
  var i = 0
  while i < min(lead, w):
    prefix(i)
    i += 32
  var x = 0
  while x + lead + 32 < w:
    prefix(x + lead)
    emit32(x)
    prefix(x + lead + 32)
    emit32(x + 32)
    x += 64
  if x + lead < w:
    prefix(x + lead)
    emit32(x)
    x += 32
  # P[x] = P[w-1] to the right: the padding columns add nothing, so `carry` is it
  i = (w + 31) and not 31
  let stop = i + r
  while i < stop:
    storeu(p + 2 * i, carry)
    i += 16
  while x < w:
    emit32(x)
    x += 32

# ---- per-column constants ----

proc divisor(n: int; hrs: bool): tuple[k, h, m: int] =
  if hrs:
    return ((32768 + n - 1) div n, n shr 1, 0)
  let s = fastLog2(n - 1)
  let t = 1 shl (16 + s)
  if n == 196: (t div n, n shr 1 + 1, 1 shl (16 - s))
  else: ((t + n - 1) div n, n shr 1, 1 shl (16 - s))

proc nxAt(x, w, r: int): int {.inline.} = min(x + r, w - 1) - max(x - r, 0) + 1

proc tables16(kp, hp, mp, dh: U16s; w, w32, r, ny, oldNy: int; hrs: bool) =
  ## k, h, m for vertical count ny; dh = h(ny) - h(oldNy) mod 2^16.
  template put(x: int; c, o: untyped) =
    kp[x] = uint16(c.k)
    hp[x] = uint16(c.h)
    mp[x] = uint16(c.m and 0xFFFF)
    dh[x] = cast[uint16](int16(c.h - (if oldNy == 0: 0 else: o.h)))
  let nx = 2 * r + 1
  let c = divisor(max(nx * ny, 3), hrs)
  let o = divisor(max(nx * oldNy, 3), hrs)
  for x in 0 ..< w32: put(x, c, o)
  var x = 0
  while x < w:
    if x == r and w - r > r: x = w - r
    let n = nxAt(x, w, r)
    put(x, divisor(max(n * ny, 3), hrs), divisor(max(n * oldNy, 3), hrs))
    inc x

proc tablesWide(rc, dh: ptr uint8; w, w32, r, ny, oldNy: int) =
  ## Reciprocals and bias changes, 16 columns per block: 8 even, then 8 odd.
  let
    one = set1_ps(1.0)
    scale = set1_ps(65536.0)
    ulp = set1_epi32(1)
    vr = set1_epi32(int32(r))
    vlast = set1_epi32(int32(w - 1))
    vny = set1_epi32(int32(ny))
    vold = set1_epi32(int32(oldNy))
    evens = setr_epi32(0, 2, 4, 6, 8, 10, 12, 14)
    full = set1_epi32(int32(2 * r + 1))
  template count(xv: M256i): M256i =
    max_epi32(add_epi32(sub_epi32(min_epi32(add_epi32(xv, vr), vlast),
      max_epi32(sub_epi32(xv, vr), setzero())), ulp), ulp)
  template recip(n: M256i): M256 =
    castsi256_ps(add_epi32(castps_si256(div_ps(one, cvtepi32_ps(n))), ulp))
  template bias(nx: M256i): M256i =
    sub_epi32(srli_epi32(mullo_epi32(nx, vny), 1),
              srli_epi32(mullo_epi32(nx, vold), 1))
  let inner = recip(mullo_epi32(full, vny))
  let innerOdd = mul_ps(inner, scale)
  let innerDh = bias(full)
  var x = 0
  while x < w32:
    let at = 4 * x
    if x >= r and x + 15 + r <= w - 1:
      storeu_ps(rc + at, inner)
      storeu_ps(rc + (at + 32), innerOdd)
      storeu(dh + at, innerDh)
      storeu(dh + (at + 32), innerDh)
    else:
      let xe = add_epi32(set1_epi32(int32(x)), evens)
      let ne = count(xe)
      let no = count(add_epi32(xe, ulp))
      storeu_ps(rc + at, recip(mullo_epi32(ne, vny)))
      storeu_ps(rc + (at + 32), mul_ps(recip(mullo_epi32(no, vny)), scale))
      storeu(dh + at, bias(ne))
      storeu(dh + (at + 32), bias(no))
    x += 16

# ---- frame driver ----

proc copyFrame(w, h: int) =
  let chunk = min(h, max(1, 65536 div w))
  let buf = arena(w * chunk)
  var y = 0
  while y < h:
    let n = min(chunk, h - y)
    readRows(buf, w, w, n)
    writeRows(buf, w, w, n)
    y += n

proc op2*(w, h, r: int) =
  if r == 0:
    copyFrame(w, h)
    return
  let
    thin = w < 2 or h < 2
    small = not thin and r <= SmallMax
    wide = thin or r > MediumMax
    w32 = (w + 31) and not 31
    stride = w32 + 32
    cap = min(h, (2 * r + 1 + Chunk + Chunk - 1) div Chunk * Chunk)
    ringSize = (cap + 1) * stride
    outSize = (OutRows * w + 64 + 31) and not 31
    colSize = 2 * w32 + 2 * PPad + 64      # u16 per column, padded both sides
    tabSize = 4 * w32                      # 32 bits per column
  let base = arena(ringSize + outSize + 3 * colSize + 3 * tabSize)
  let
    zero = base + cap * stride
    outb = base + ringSize
    cbuf = outb + outSize                  # column sums (also initial sums)
    pbuf = cbuf + colSize
    hbuf = pbuf + colSize
    v = hbuf + colSize                     # V; small path: k
    ta = v + tabSize                       # rc; u16 paths: k, m
    dh = ta + tabSize
    c = cbuf + PPad
    p = pbuf + PPad

  for i in 0 ..< cap:                      # zero the row padding
    let row = base + i * stride
    storeu(row + w, setzero())
    storeu(row + (stride - 32), setzero())
  for i in 0 ..< stride div 32:
    storeu(zero + 32 * i, setzero())
  for i in 0 ..< colSize div 32:
    storeu(cbuf + 32 * i, setzero())
    storeu(pbuf + 32 * i, setzero())

  var loaded = 0
  template ensure(need: int) =
    while loaded < need:
      let n = min(Chunk, h - loaded)
      readRows(base + (loaded mod cap) * stride, stride, w, n)
      loaded += n
  template rowAt(j: int): ptr uint8 =
    base + (j mod cap) * stride

  # column sums of rows 0 ..< r
  let first = min(r, h)
  ensure(first)
  for j in 0 ..< first:
    let row = rowAt(j)
    var x = 0
    while x < w:
      let cc = c + 2 * x
      storeu(cc, add_epi16(loadu(cc), cvtepu8_epi16(mm_loadu(row + x))))
      x += 16

  let cs = u16s(c)
  let
    kp = ta
    mp = ta + 2 * w32
    hp = hbuf
    dh16 = dh
  if not small:
    # c is zero on both sides, so the sliding sum needs no edge cases
    var sum = 0
    for x in 0 ..< r: sum += int(cs[x])
    let v32 = cast[I32s](v)
    for x in 0 ..< w32:
      sum += int(cs[x + r]) - int(u16s(c + (-2 * r - 2))[x])
      if wide:
        v32[(x and not 15) + (x and 1) * 8 + ((x and 15) shr 1)] = int32(sum)
      else:
        u16s(v)[x] = uint16(sum)

  var curNy = -1
  var filled = 0
  for y in 0 ..< h:
    ensure(min(h, y + r + 1))
    let newp = if y + r < h: rowAt(y + r) else: zero
    let oldp = if y > r: rowAt(y - r - 1) else: zero
    let ny = min(y + r, h - 1) - max(y - r, 0) + 1
    let vary = ny != curNy          # true in row 0: it adds the bias
    if ny != curNy:
      let oldNy = max(curNy, 0)
      if wide:
        tablesWide(ta, dh, w, w32, r, ny, oldNy)
      else:
        tables16(u16s(kp), u16s(hp), u16s(mp), u16s(dh16), w, w32, r, ny, oldNy,
                 small and r == 1)
      curNy = ny
    let dst = outb + filled * w
    if small:
      case r
      of 1: kSmall[1](newp, oldp, dst, c, kp, hp, mp, w)
      of 2: kSmall[2](newp, oldp, dst, c, kp, hp, mp, w)
      of 3: kSmall[3](newp, oldp, dst, c, kp, hp, mp, w)
      of 4: kSmall[4](newp, oldp, dst, c, kp, hp, mp, w)
      of 5: kSmall[5](newp, oldp, dst, c, kp, hp, mp, w)
      else: kSmall[6](newp, oldp, dst, c, kp, hp, mp, w)
    else:
      if wide:
        if vary: kFar[true, true](newp, oldp, p, v, ta, mp, dh, dst, r, w)
        else: kFar[true, false](newp, oldp, p, v, ta, mp, dh, dst, r, w)
      else:
        if vary: kFar[false, true](newp, oldp, p, v, kp, mp, dh16, dst, r, w)
        else: kFar[false, false](newp, oldp, p, v, kp, mp, dh16, dst, r, w)
    inc filled
    if filled == OutRows:
      writeRows(outb, w, w, filled)
      filled = 0
  writeRows(outb, w, w, filled)
