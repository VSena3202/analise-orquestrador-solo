## Operação 1: reconstrução de linhas.
##
## Linhas 0, 1 e 2 são resolvidas uma a uma. As linhas 3 e 4 têm dependência
## serial à esquerda e são reunidas em ondas de 32: a pista j anda uma coluna
## atrás da pista j-1, de modo que A, B e C já existem a cada passo.
import simd, sysio
{.push raises: [].}

const
  Ring = 112            ## linhas brutas residentes
  Lanes = 32
  Few = 3               ## até aqui a versão escalar custa menos que uma onda
  carry15: array[32, uint8] = [
    15'u8, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,
    15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15]

func activeTable(): array[64, uint8] {.compileTime.} =
  for i in 0 ..< 32: result[i] = 255
const active = activeTable()

type
  Wave = object
    n: int                          ## pistas ocupadas
    direct: int                     ## pistas cujo B vem (ao menos em parte) da memória
    avg, paeth: int
    res, up: array[Lanes, int]      ## deslocamento da linha de resíduos e da linha B
    link: array[Lanes, uint8]       ## 255 se B inclui a pista anterior
    isAvg: array[Lanes, uint8]

proc subRow(p: P8, w: int) =
  var
    x = 0
    c = zero()
  while x < w:
    var v = load(p, x)
    v = add8(v, shl128(v, 1))
    v = add8(v, shl128(v, 2))
    v = add8(v, shl128(v, 4))
    v = add8(v, shl128(v, 8))
    v = add8(v, shuf8(perm128(v, v, 0x08), loadC(carry15)))
    v = add8(v, c)
    store(p, x, v)
    c = set8(cast[int8](p[x + 31]))
    x += 32

proc addRow(p, q: P8, w: int) =
  ## p += q
  var x = 0
  while x + 128 <= w:
    store(p, x, add8(load(p, x), load(q, x)))
    store(p, x + 32, add8(load(p, x + 32), load(q, x + 32)))
    store(p, x + 64, add8(load(p, x + 64), load(q, x + 64)))
    store(p, x + 96, add8(load(p, x + 96), load(q, x + 96)))
    x += 128
  while x < w:
    store(p, x, add8(load(p, x), load(q, x)))
    x += 32

proc serialRow(dst, res, up: P8, w: int, avg: bool) =
  var a, c = 0
  for x in 0 ..< w:
    let b = int(up[x])
    var pred: int
    if avg:
      pred = (a + b) shr 1
    else:
      let
        pa = abs(b - c)
        pb = abs(a - c)
        pc = abs(a + b - 2 * c)
      pred = if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
    a = (int(res[x]) + pred) and 255
    c = b
    dst[x] = uint8(a)

template paethOf(a, b, c: V): V =
  ## Com u = c-min(a,b) e v = max(a,b)-c saturados em zero, Paeth escolhe o
  ## máximo se v >= 2u, o mínimo se u >= 2v e c nos demais casos.
  let
    hi = maxu8(a, b)
    lo = minu8(a, b)
    u = subsu8(c, lo)
    v = subsu8(hi, c)
    takeHi = eq8(maxu8(addsu8(u, u), v), v)
    takeLo = eq8(maxu8(addsu8(v, v), u), u)
  blendv(blendv(c, lo, takeLo), hi, takeHi)

template avgOf(a, b: V): V =
  sub8(avgu8(a, b), vand(vxor(a, b), set8(1)))

proc runWave[hasAvg, hasPaeth, sparse: static bool](
    wv: ptr Wave, base, stage: P8, stride, w: int) =
  ## `sparse`: só a pista 0 busca B na memória e todas as outras estão ligadas.
  var ri {.noinit.}, xi {.noinit.}: GatherIdx
  var tile {.noinit.}: Tile
  for j in 0 ..< Lanes:
    setRow(ri, j, wv.res[j] - j)
    when not sparse: setRow(xi, j, wv.up[j] - j)
  let
    tmp = cast[P8](addr tile[0])
    rp = cast[P8](addr ri[0])
    xp = cast[P8](addr xi[0])
    r0 = load(rp, 0)
    r1 = load(rp, 32)
    r2 = load(rp, 64)
    r3 = load(rp, 96)
    link = load(cast[P8](addr wv.link[0]), 0)
    avgMask = load(cast[P8](addr wv.isAvg[0]), 0)
    first = base +! wv.up[0]
  var
    a = zero()
    c = zero()
    t = 0
  template step(head: static bool, k: int, res, x, dest: untyped) =
    var b = alignr(a, perm128(a, a, 0x08), 15)
    when sparse:
      b = vor(b, insertLow(first, t + k))
    else:
      b = add8(vand(b, link), x)
    when head:
      let on = load(cast[P8](unsafeAddr active[0]), 31 - t - k)
      b = vand(b, on)
    let pred =
      when hasAvg and hasPaeth: blendv(paethOf(a, b, c), avgOf(a, b), avgMask)
      elif hasAvg: avgOf(a, b)
      else: paethOf(a, b, c)
    when head: a = vand(add8(pred, res), on)
    else: a = add8(pred, res)
    c = b
    let dest = a
  template group(head: static bool, g: int) =
    block:
      gatherCols(base, t, r0, r1, r2, r3, q0, q1, q2, q3)
      when sparse:
        template x0: untyped = 0
        template x1: untyped = 0
        template x2: untyped = 0
        template x3: untyped = 0
      else:
        gatherCols(base, t, load(xp, 0), load(xp, 32), load(xp, 64), load(xp, 96),
                   x0, x1, x2, x3)
      step(head, 0, q0, x0, v0)
      step(head, 1, q1, x1, v1)
      step(head, 2, q2, x2, v2)
      step(head, 3, q3, x3, v3)
      putCols(tmp, g, v0, v1, v2, v3)
      t += 4
  let last = w + wv.n - 1
  while t < last:
    if t == 0:
      for g in 0 ..< 8: group(true, g)
    else:
      for g in 0 ..< 8: group(false, g)
    let idx = tileStride()
    var d = stage +! (t - 32)
    for j in 0 ..< wv.n:
      store(d, 0, tileRow(tmp, tileOff(j), idx))
      d = d +! (stride - 1)

proc unfilter*(w, h: int) =
  let
    slot = w + 33
    cap = min(h, Ring)
    sst = w + 64                       # passo das linhas geradas pela onda
    ringAt = 64
    stageAt = ringAt + cap * slot + 32
    zeroAt = stageAt + Lanes * sst + 32
    aboveAt = zeroAt + w + 128
    area = workArea(aboveAt + w + 128)
    ring = area +! (ringAt + 1)        # pixel 0 da linha 0; o filtro fica em -1
  var
    wv {.noinit.}: Wave
    dest {.noinit.}: array[Ring, int]  # onde está (ou estará) cada linha pronta
    base {.noinit.}: array[Ring, int]  # linha 2 pendente: pista de que depende
  fillRow(area +! (zeroAt - 32), 0, w + 128)
  fillRow(area +! aboveAt, 0, w + 32)
  var
    y = 0
    loaded = 0
    head = 0                           # posição da linha y no anel
  template at(k: int): int =
    (let s = head + k; ringAt + 1 + (if s >= cap: s - cap else: s) * slot)
  while y < h:
    let goal = min(h, y + cap)
    while loaded < goal:
      queueRead(area +! (at(loaded - y) - 1), w + 1)
      inc loaded
    flushRead()

    wv.n = 0
    wv.direct = 0
    wv.avg = 0
    wv.paeth = 0
    var
      k = 0
      above = aboveAt
      # -1: linha acima pronta; -2: a própria linha acima é a última pista;
      # >= 0: linha 2 pendente, com soma parcial em `above`, sobre essa pista
      state = -1
    let avail = goal - y
    while k < avail:
      let
        row = at(k)
        p = area +! row
        f = p[-1]
      dest[k] = row
      base[k] = -1
      if f >= 3:
        if wv.n == Lanes: break
        let j = wv.n
        wv.res[j] = row
        wv.up[j] = if state == -2: zeroAt else: above
        wv.link[j] = if state == -1: 0'u8 else: 255'u8
        if state != -2: inc wv.direct
        wv.isAvg[j] = if f == 3: 255'u8 else: 0'u8
        if f == 3: inc wv.avg else: inc wv.paeth
        inc wv.n
        dest[k] = stageAt + j * sst
        state = -2
      elif f == 2:
        if state == -1:
          addRow(p, area +! above, w)
        elif state == -2:
          state = wv.n - 1
          base[k] = state
        else:
          addRow(p, area +! above, w)
          base[k] = state
      else:
        if f == 1: subRow(p, w)
        state = -1
      above = row
      inc k

    if wv.n > 0:
      if wv.n <= Few:
        for j in 0 ..< wv.n:
          # B = linha da memória + pista anterior, se ligada
          let
            up = area +! wv.up[j]
            d = area +! (stageAt + j * sst)
          var src = up
          if wv.link[j] != 0:
            let prev = d +! -sst
            if wv.up[j] == zeroAt: src = prev
            else:
              copyRow(area +! (stageAt + (Lanes - 1) * sst), up, w)
              src = area +! (stageAt + (Lanes - 1) * sst)
              addRow(src, prev, w)
          serialRow(d, area +! wv.res[j], src, w, wv.isAvg[j] != 0)
      else:
        for j in wv.n ..< Lanes:
          wv.res[j] = zeroAt
          wv.up[j] = zeroAt
          wv.link[j] = 255
          wv.isAvg[j] = 0
        let
          stage = area +! stageAt
          sparse = wv.direct == 1
        template go(a, p: static bool) =
          if sparse: runWave[a, p, true](addr wv, area, stage, sst, w)
          else: runWave[a, p, false](addr wv, area, stage, sst, w)
        if wv.avg == 0: go(false, true)
        elif wv.paeth == 0: go(true, false)
        else: go(true, true)
      for i in 0 ..< k:
        if base[i] >= 0:
          addRow(area +! dest[i], area +! (stageAt + base[i] * sst), w)
    for i in 0 ..< k:
      queueWrite(area +! dest[i], w)
    flushWrite()
    y += k
    if y < h:
      copyRow(area +! aboveAt, area +! dest[k - 1], w)
    head += k
    if head >= cap: head -= cap
{.pop.}
