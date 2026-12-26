## Implementação escalar direta das cinco operações. Atende processadores sem
## AVX2 e serve de oráculo nos testes (`-d:portableOnly`).
import bio

type Img = seq[uint8]

proc reconstruct(src: Img, w, h: int): Img =
  result = newSeq[uint8](w * h)
  for y in 0 ..< h:
    let kind = src[y * (w + 1)]
    for x in 0 ..< w:
      let
        a = if x > 0: int(result[y * w + x - 1]) else: 0
        b = if y > 0: int(result[(y - 1) * w + x]) else: 0
        c = if x > 0 and y > 0: int(result[(y - 1) * w + x - 1]) else: 0
      let pred = case kind
        of 1: a
        of 2: b
        of 3: (a + b) div 2
        of 4:
          let p = a + b - c
          let (pa, pb, pc) = (abs(p - a), abs(p - b), abs(p - c))
          if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
        else: 0
      result[y * w + x] = uint8((int(src[y * (w + 1) + 1 + x]) + pred) and 255)

proc smooth(src: Img, w, h, r: int): Img =
  result = newSeq[uint8](w * h)
  var cols = newSeq[int](w)
  for y in 0 ..< min(r, h):
    for x in 0 ..< w: cols[x] += int(src[y * w + x])
  for y in 0 ..< h:
    for x in 0 ..< w:
      if y + r < h: cols[x] += int(src[(y + r) * w + x])
      if y > r: cols[x] -= int(src[(y - r - 1) * w + x])
    let rows = min(y + r, h - 1) - max(y - r, 0) + 1
    var s = 0
    for x in 0 ..< min(r, w): s += cols[x]
    for x in 0 ..< w:
      if x + r < w: s += cols[x + r]
      if x > r: s -= cols[x - r - 1]
      let n = rows * (min(x + r, w - 1) - max(x - r, 0) + 1)
      result[y * w + x] = uint8((2 * s + n) div (2 * n))

proc contour(src: Img, w, h: int): Img =
  result = newSeq[uint8](w * h)
  for y in 0 ..< h:
    for x in 0 ..< w:
      template p(dx, dy: int): int =
        int(src[clamp(y + dy, 0, h - 1) * w + clamp(x + dx, 0, w - 1)])
      let
        gx = p(1, -1) + 2 * p(1, 0) + p(1, 1) - p(-1, -1) - 2 * p(-1, 0) - p(-1, 1)
        gy = p(-1, 1) + 2 * p(0, 1) + p(1, 1) - p(-1, -1) - 2 * p(0, -1) - p(1, -1)
      result[y * w + x] = uint8(min(255, abs(gx) + abs(gy)))

proc localContrast(src: Img, w, h, r: int): Img =
  result = newSeq[uint8](w * h)
  var lo = newSeq[uint8](w)
  var hi = newSeq[uint8](w)
  for y in 0 ..< h:
    for x in 0 ..< w:
      lo[x] = 255
      hi[x] = 0
    for v in max(0, y - r) .. min(h - 1, y + r):
      for x in 0 ..< w:
        lo[x] = min(lo[x], src[v * w + x])
        hi[x] = max(hi[x], src[v * w + x])
    for x in 0 ..< w:
      var (a, b) = (255'u8, 0'u8)
      for u in max(0, x - r) .. min(w - 1, x + r):
        a = min(a, lo[u])
        b = max(b, hi[u])
      result[y * w + x] = b - a

proc distance(src: Img, w, h: int): Img =
  result = newSeq[uint8](w * h)
  template relax(i, j: int) =
    if result[j] < 255: result[i] = min(result[i], result[j] + 1)
  for y in 0 ..< h:
    for x in 0 ..< w:
      let i = y * w + x
      result[i] = if src[i] == 0: 0 else: 255
      if x > 0: relax(i, i - 1)
      if y > 0: relax(i, i - w)
  for y in countdown(h - 1, 0):
    for x in countdown(w - 1, 0):
      let i = y * w + x
      if x < w - 1: relax(i, i + 1)
      if y < h - 1: relax(i, i + w)

proc portableFrame*(op, r, w, h: int) =
  var src = newSeq[uint8]((if op == 1: w + 1 else: w) * h)
  readExact(addr src[0], src.len)
  let res = case op
    of 1: reconstruct(src, w, h)
    of 2: smooth(src, w, h, r)
    of 3: contour(src, w, h)
    of 4: localContrast(src, w, h, r)
    else: distance(src, w, h)
  writeAll(unsafeAddr res[0], res.len)
