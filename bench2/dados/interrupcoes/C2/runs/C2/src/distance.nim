## Operação 5: distância Manhattan à fonte mais próxima, saturada em 255.
##
## Horizontal exata por linha (duas varreduras sobre ladrilhos transpostos de
## 32 linhas), depois descida e subida verticais com soma saturada. A subida só
## precisa olhar 255 linhas à frente: o que está além é resumido por ladrilho.
import simd, sysio
{.push raises: [].}

const
  TileRows = 32
  MinRing = 288                 ## 255 linhas de alcance mais um ladrilho
  Budget = 640 * 1024           ## alvo do anel quando a imagem não cabe nele
  Far = 0xFF'u8

proc sweepTile[summary: static bool](raw, sweep, prev, sums: P8, s: int) =
  ## raw: 32 linhas de passo s, substituídas pela distância que considera a
  ## própria linha e as de cima. sums[x] = min(raw[j][x] + j) no ladrilho.
  var
    ri {.noinit.}: GatherIdx
    tile {.noinit.}: Tile
  for j in 0 ..< TileRows: setRow(ri, j, j * s)
  let
    rp = cast[P8](addr ri[0])
    tmp = cast[P8](addr tile[0])
    one = set8(1)
  block:
    let
      r0 = load(rp, 0)
      r1 = load(rp, 32)
      r2 = load(rp, 64)
      r3 = load(rp, 96)
    var
      f = set8(-1)
      x = 0
      d = sweep
    template go(c: V, k: int) =
      f = vandnot(eq8(c, zero()), addsu8(f, one))
      store(d, k * 32, f)
    while x < s:
      gatherCols(raw, x, r0, r1, r2, r3, c0, c1, c2, c3)
      go(c0, 0)
      go(c1, 1)
      go(c2, 2)
      go(c3, 3)
      d = d +! 128
      x += 4
  var
    g = set8(-1)
    x = s - 32
  while x >= 0:
    let d = sweep +! x * 32
    template group(k: int) =
      block:
        g = minu8(addsu8(g, one), load(d, k * 128 + 96))
        let v3 = g
        g = minu8(addsu8(g, one), load(d, k * 128 + 64))
        let v2 = g
        g = minu8(addsu8(g, one), load(d, k * 128 + 32))
        let v1 = g
        g = minu8(addsu8(g, one), load(d, k * 128))
        putCols(tmp, k, g, v1, v2, v3)
    group(7)
    group(6)
    group(5)
    group(4)
    group(3)
    group(2)
    group(1)
    group(0)
    let idx = tileStride()
    var
      acc = load(prev, x)
      sum = set8(-1)
      p = raw +! x
    template down(j, off: int) =
      acc = minu8(addsu8(acc, one), tileRow(tmp, tileOff(j), idx))
      store(p, off, acc)
      when summary:
        sum = minu8(sum, addsu8(acc, set8(cast[int8](uint8(j)))))
    template pair(j: int) =
      down(j, 0)
      down(j + 1, s)
      p = p +! 2 * s
    pair(0)
    pair(2)
    pair(4)
    pair(6)
    pair(8)
    pair(10)
    pair(12)
    pair(14)
    pair(16)
    pair(18)
    pair(20)
    pair(22)
    pair(24)
    pair(26)
    pair(28)
    pair(30)
    when summary: store(sums, x, sum)
    x -= 32

proc climb(ring, carry: P8, s, first, last: int) =
  ## Subida nas linhas contíguas last..first do anel; carry entra e sai.
  let one = set8(1)
  var x = 0
  while x < s:
    var
      acc = load(carry, x)
      p = ring +! (x + last * s)
      n = last - first + 1
    template up(off: int) =
      acc = minu8(addsu8(acc, one), load(p, off))
      store(p, off, acc)
    while n >= 4:
      up(0)
      up(-s)
      up(-2 * s)
      p = p +! -2 * s
      up(-s)
      p = p +! -2 * s
      n -= 4
    while n > 0:
      up(0)
      p = p +! -s
      dec n
    store(carry, x, acc)
    x += 32

proc distance*(w, h: int) =
  let
    s = roundUp(w, 32)
    full = roundUp(h, TileRows)
    cap = min(full, max(MinRing, (Budget div s) and not (TileRows - 1)))
    tiles = cap div TileRows
    whole = cap == full
    prevAt = s * TileRows
    carryAt = prevAt + s
    sumsAt = carryAt + s
    ringAt = sumsAt + (if whole: 0 else: tiles * s)
    area = workArea(ringAt + cap * s)
    prev = area +! prevAt
    carry = area +! carryAt
    ring = area +! ringAt
  fillRow(prev, -1, s)
  if s != w:
    # Colunas de enchimento nunca são fontes, nem depois de reaproveitadas.
    for i in 0 ..< cap:
      for x in w ..< s: (ring +! i * s)[x] = Far
  var
    loaded = 0                   # linhas varridas, múltiplo de 32
    y = 0                        # primeira linha ainda não emitida
  while y < h:
    while loaded < full and loaded - y < cap:
      let
        t = (loaded div TileRows) mod tiles
        raw = ring +! t * TileRows * s
        n = min(TileRows, h - loaded)
        above = if loaded == 0: prev
                else: ring +! ((loaded - 1) mod cap) * s
      readRows(raw, s, w, n)
      if n < TileRows: fillRow(raw +! n * s, -1, (TileRows - n) * s)
      if whole: sweepTile[false](raw, area, above, nil, s)
      else: sweepTile[true](raw, area, above, area +! (sumsAt + t * s), s)
      loaded += TileRows
    let stop = if loaded == full: full else: loaded - 256
    fillRow(carry, -1, s)
    # Resumo do que está além do trecho emitido.
    var t = loaded div TileRows - 1
    while t >= stop div TileRows:
      let sums = area +! (sumsAt + (t mod tiles) * s)
      var x = 0
      while x < s:
        store(carry, x, minu8(addsu8(load(carry, x), set8(32)), load(sums, x)))
        x += 32
      dec t
    # O trecho y ..< stop ocupa um ou dois segmentos do anel.
    let
      a = y mod cap
      n = stop - y
      n1 = min(n, cap - a)
      real = min(stop, h) - y
    if n > n1: climb(ring, carry, s, 0, n - n1 - 1)
    climb(ring, carry, s, a, a + n1 - 1)
    writeRows(ring +! a * s, s, w, min(n1, real))
    if real > n1: writeRows(ring, s, w, real - n1)
    y = stop
{.pop.}
