## Implementação escalar de quadro inteiro. Atende quadros estreitos (W < 128),
## CPUs sem AVX2 e serve de segunda implementação nos testes.
import simd, cameraio

proc unfilter(src, dst: Bytes, w, h: int) =
  for y in 0 ..< h:
    let s = src +! (y * (w + 1) + 1)
    let d = dst +! (y * w)
    let u = d +! (-w)
    let f = src[y * (w + 1)]
    var a, c = 0
    for x in 0 ..< w:
      let b = if y > 0: int(u[x]) else: 0
      let p = case f
        of 1: a
        of 2: b
        of 3: (a + b) shr 1
        of 4:
          let pa = abs(b - c)
          let pb = abs(a - c)
          let pc = abs(a + b - 2 * c)
          if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
        else: 0
      a = (int(s[x]) + p) and 255
      c = b
      d[x] = uint8(a)

proc blur(src, dst: Bytes, w, h, r: int) =
  var col {.noinit.}: array[2048, int32]
  for x in 0 ..< w: col[x] = 0
  for y in 0 ..< min(r, h):
    for x in 0 ..< w: col[x] += int32(src[y * w + x])
  for y in 0 ..< h:
    if y + r < h:
      for x in 0 ..< w: col[x] += int32(src[(y + r) * w + x])
    if y - r - 1 >= 0:
      for x in 0 ..< w: col[x] -= int32(src[(y - r - 1) * w + x])
    let rows = min(y + r, h - 1) - max(y - r, 0) + 1
    var s = 0'u32
    for x in 0 ..< min(r, w): s += uint32(col[x])
    for x in 0 ..< w:
      if x + r < w: s += uint32(col[x + r])
      if x - r - 1 >= 0: s -= uint32(col[x - r - 1])
      let n = uint32(rows * (min(x + r, w - 1) - max(x - r, 0) + 1))
      dst[y * w + x] = uint8((s + n div 2) div n)

proc sobel(src, dst: Bytes, w, h: int) =
  for y in 0 ..< h:
    let t = src +! (max(y - 1, 0) * w)
    let m = src +! (y * w)
    let b = src +! (min(y + 1, h - 1) * w)
    for x in 0 ..< w:
      let l = max(x - 1, 0)
      let r = min(x + 1, w - 1)
      let gx = int(t[r]) - int(t[l]) + 2 * (int(m[r]) - int(m[l])) + int(b[r]) - int(b[l])
      let gy = int(b[l]) - int(t[l]) + 2 * (int(b[x]) - int(t[x])) + int(b[r]) - int(t[r])
      dst[y * w + x] = uint8(min(255, abs(gx) + abs(gy)))

template slide(op: untyped, src, dst: Bytes, n, stride, r: int) =
  ## Extremo em janela recortada por blocos de van Herk sobre uma linha.
  let k = 2 * r + 1
  var suf {.noinit.}, pre {.noinit.}: array[2048, uint8]
  for i in 0 ..< n:
    let v = src[i * stride]
    pre[i] = if i mod k == 0: v else: op(pre[i - 1], v)
  for i in countdown(n - 1, 0):
    let v = src[i * stride]
    suf[i] = if i == n - 1 or i mod k == k - 1: v else: op(suf[i + 1], v)
  for i in 0 ..< n:
    let lo = i - r
    let hi = min(i + r, n - 1)
    dst[i * stride] =
      if lo <= 0: pre[hi]
      elif lo div k == hi div k: # janela alinhada ao bloco ou recortada em n-1
        (if lo mod k == 0: pre[hi] else: suf[lo])
      else: op(suf[lo], pre[hi])

proc contrast(src, dst, tmp: Bytes, w, h, r: int) =
  for y in 0 ..< h:
    slide(max, src +! (y * w), tmp +! (y * w), w, 1, r)
    slide(min, src +! (y * w), dst +! (y * w), w, 1, r)
  for x in 0 ..< w:
    slide(max, tmp +! x, tmp +! x, h, w, r)
    slide(min, dst +! x, dst +! x, h, w, r)
  for i in 0 ..< w * h: dst[i] = tmp[i] - dst[i]

proc distance(p: Bytes, w, h: int) =
  for y in 0 ..< h:
    var a = 255
    for x in 0 ..< w:
      let i = y * w + x
      a = min(a + 1, 255)
      if y > 0: a = min(a, int(p[i - w]) + 1)
      if p[i] == 0: a = 0
      p[i] = uint8(a)
  for y in countdown(h - 1, 0):
    var a = 255
    for x in countdown(w - 1, 0):
      let i = y * w + x
      a = min(a + 1, int(p[i]))
      if y < h - 1: a = min(a, int(p[i + w]) + 1)
      p[i] = uint8(a)

proc scalarFrame*(op, r, w, h: int) =
  let n = w * h
  let inLen = if op == 1: n + h else: n
  let buf = arena(inLen + 2 * n + 16)
  let dst = buf +! inLen
  readFull(buf, inLen)
  case op
  of 1: unfilter(buf, dst, w, h)
  of 2: blur(buf, dst, w, h, r)
  of 3: sobel(buf, dst, w, h)
  of 4: contrast(buf, dst, dst +! n, w, h, r)
  else:
    distance(buf, w, h)
    writeFull(buf, n)
    return
  writeFull(dst, n)
