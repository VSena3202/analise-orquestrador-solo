## Operação 4: máximo menos mínimo na janela recortada.
##
## Horizontal: janelas de comprimento 2^j por duplicação, e duas delas,
## sobrepostas, cobrem w = 2r+1. Vertical: van Herk/Gil-Werman, com os sufixos
## do bloco anterior no mesmo anel que recebe as linhas do bloco atual.
## Replicar a borda equivale a recortar: toda janela recortada contém o pixel
## de borda que é replicado.
import simd, sysio
{.push raises: [].}

const
  InRows = 16
  OutRows = 16
  Pad = 128
  LevelLen = 2432          ## bytes por nível; cobre -192 .. 2048+192
  LevelZero = 192

type Rows = object         ## ponteiros de uma linha da passagem vertical
  src: P8                  ## linha de entrada com bordas replicadas
  slot: P8                 ## linha do anel: máximos e, em +mn, mínimos
  suf: P8                  ## sufixos do bloco anterior, mesma disposição
  prefIn, pref: P8         ## prefixos acumulados
  dst: P8

template lvMax(j: int): int = (j - 1) * LevelLen + LevelZero
template lvMin(j: int): int = (j + 5) * LevelLen + LevelZero

proc filterRow[k: static int](q: ptr Rows, levels: P8, w, r, mn: int) =
  let
    src = q.src
    slot = q.slot
    suf = q.suf
    prefIn = q.prefIn
    pref = q.pref
    dst = q.dst
    # Bloco inicial alinhado a r (mod 32), entre -30 e 1.
    x0 = r - ((r + 30) and not 31)
  block:
    # Janelas inteiramente à esquerda do primeiro bloco valem o pixel de borda.
    let edge = set8(cast[int8](src[0]))
    template seed(j: static int) =
      when j < k or k < 6 and j == k:
        store(levels, lvMax(j) + x0 - (1 shl j) - 31, edge)
        store(levels, lvMin(j) + x0 - (1 shl j) - 31, edge)
    seed(1)
    seed(2)
    seed(3)
    seed(4)
    seed(5)
    when k <= 6:
      store(levels, lvMax(k) + x0 - (1 shl k) - 31, edge)
      store(levels, lvMin(k) + x0 - (1 shl k) - 31, edge)
      store(levels, lvMax(k) + x0 - (1 shl k) - 63, edge)
      store(levels, lvMin(k) + x0 - (1 shl k) - 63, edge)
  template cascade(x: int, hi, lo: untyped) =
    var
      hi = load(src, x)
      lo = hi
    hi = maxu8(hi, load(src, x - 1))
    lo = minu8(lo, load(src, x - 1))
    template level(j: static int) =
      ## do nível j (posição x-2^j+1) para o nível j+1
      when j < k:
        store(levels, lvMax(j) + x - (1 shl j) + 1, hi)
        store(levels, lvMin(j) + x - (1 shl j) + 1, lo)
        hi = maxu8(hi, load(levels, lvMax(j) + x - (2 shl j) + 1))
        lo = minu8(lo, load(levels, lvMin(j) + x - (2 shl j) + 1))
    level(1)
    level(2)
    level(3)
    level(4)
    level(5)
    store(levels, lvMax(k) + x - (1 shl k) + 1, hi)
    store(levels, lvMin(k) + x - (1 shl k) + 1, lo)
  var x = x0
  while x < r:
    cascade(x, hi, lo)
    x += 32
  x = 0
  let lagged = levels +! -r
  while x < w:
    cascade(x + r, hi0, lo0)
    let
      hi = maxu8(hi0, load(lagged, lvMax(k) + x))
      lo = minu8(lo0, load(lagged, lvMin(k) + x))
    store(slot, x, hi)
    store(slot, mn + x, lo)
    let
      ph = maxu8(hi, load(prefIn, x))
      pl = minu8(lo, load(prefIn, mn + x))
    store(pref, x, ph)
    store(pref, mn + x, pl)
    store(dst, x, sub8(maxu8(ph, load(suf, x)), minu8(pl, load(suf, mn + x))))
    x += 32

proc suffixes(ring: P8, w, mn, last: int) =
  ## Sufixos no próprio anel, da linha `last` até a linha 1.
  let step = 2 * mn
  var x = 0
  while x < w:
    var
      p = ring +! (x + last * step)
      hi = load(p, 0)
      lo = load(p, mn)
      n = last - 1
    template one(i: int) =
      hi = maxu8(hi, load(p, -i * step))
      lo = minu8(lo, load(p, mn - i * step))
      store(p, -i * step, hi)
      store(p, mn - i * step, lo)
    while n >= 4:
      one(1)
      one(2)
      p = p +! -2 * step
      one(1)
      one(2)
      p = p +! -2 * step
      n -= 4
    while n > 0:
      one(1)
      p = p +! -step
      dec n
    x += 32

proc finishRow(a, b, dst: P8, w, mn: int) =
  ## Linhas cujas janelas passam do fim: nada novo entra.
  var x = 0
  while x < w:
    store(dst, x, sub8(maxu8(load(a, x), load(b, x)),
                       minu8(load(a, mn + x), load(b, mn + x))))
    x += 32

proc contrast*(w, h, r: int) =
  let
    size = 2 * r + 1
    mn = roundUp(w, 32)
    step = 2 * mn
    ss = mn + 2 * Pad
    inCap = min(h, InRows)
    outCap = min(h, OutRows)
    levelsAt = inCap * ss
    prefAt = levelsAt + 12 * LevelLen
    dummyAt = prefAt + step
    outAt = dummyAt + mn
    ringAt = outAt + roundUp(outCap * w + 32, 32)
    # Com h < size o anel não chega a encher.
    area = workArea(ringAt + min(size, h) * step)
    src = area +! Pad
    levels = area +! levelsAt
    pref = area +! prefAt
    dummy = area +! dummyAt
    dst = area +! outAt
    ring = area +! ringAt
  var
    k = 1
    q {.noinit.}: Rows
    outN = 0
    j = 0                      # posição de e no bloco vertical
    primed = false             # já existe bloco anterior completo
  while (2 shl k) <= size: inc k
  template emitted() =
    inc outN
    if outN == outCap:
      writeRows(dst, w, w, outN)
      outN = 0
  q.pref = pref
  for e in 0 ..< h:
    let i = e mod InRows
    if i == 0:
      let n = min(inCap, h - e)
      readRows(src, ss, w, n)
      for m in 0 ..< n:
        let p = src +! m * ss
        fillRow(p +! -64, cast[int8](p[0]), 64)
        fillRow(p +! w, cast[int8](p[w - 1]), 96)
    q.src = src +! i * ss
    q.slot = ring +! j * step
    q.prefIn = if j == 0: q.slot else: pref
    q.suf = if primed and j < size - 1: ring +! (j + 1) * step else: pref
    q.dst = if e >= r: dst +! outN * w else: dummy
    case k
    of 1: filterRow[1](addr q, levels, w, r, mn)
    of 2: filterRow[2](addr q, levels, w, r, mn)
    of 3: filterRow[3](addr q, levels, w, r, mn)
    of 4: filterRow[4](addr q, levels, w, r, mn)
    of 5: filterRow[5](addr q, levels, w, r, mn)
    else: filterRow[6](addr q, levels, w, r, mn)
    if e >= r: emitted()
    inc j
    if j == size:
      suffixes(ring, w, mn, size - 1)
      primed = true
      j = 0
  # Fim da imagem: j linhas do bloco atual estão em pref.
  let valid = j                # linhas do bloco atual já recebidas
  var wrapped = valid == 0
  for e in h ..< h + r:
    if j == size:
      suffixes(ring, w, mn, valid - 1)
      primed = true
      wrapped = true
      j = 0
    if e >= r:
      let d = dst +! outN * w
      if wrapped:
        let s = ring +! (j + 1) * step
        finishRow(s, s, d, w, mn)
      elif primed and j < size - 1:
        finishRow(pref, ring +! (j + 1) * step, d, w, mn)
      else:
        finishRow(pref, pref, d, w, mn)
      emitted()
    inc j
  if outN > 0: writeRows(dst, w, w, outN)
{.pop.}
