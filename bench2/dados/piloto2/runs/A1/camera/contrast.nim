## Operação 4: máximo menos mínimo na janela recortada.
##
## Horizontal: extremos de comprimento crescente por sobreposição (cada nível
## combina 2 a 4 cópias deslocadas). Vertical: van Herk/Gil-Werman em blocos de
## n = 2r+1 linhas; o anel guarda linhas ainda não usadas e, depois de fechado
## o bloco, os extremos acumulados de baixo para cima, no mesmo lugar.
import simd, bio
{.localPassC: "-mavx2".}

const
  margin = 64
  gap = maxSide + 2 * margin     ## distância constante entre mínimos e máximos
  rowPair = 2 * gap
  srcStart = margin
  srcBytes = 128 * 1024
  ringStart = srcStart + srcBytes + 2 * margin
  maxLevels = 4                  ## 4 * 4 * 4 * 2 >= 127

type
  Pair = array[rowPair, uint8]   ## linha de mínimos e, a `gap` bytes, de máximos
  Level = object
    taps: int
    shift: array[3, int]

var
  tmp, acc, neutral, scratch: Pair

template widest(taps: static int, hiGap: int, p: pointer, lo, hi: untyped) =
  ## Extremos de `taps` leituras a partir de p, nos deslocamentos s0, s1, s2.
  var lo {.inject.} = load(p)
  var hi {.inject.} = when hiGap == 0: lo else: load(at(p, hiGap))
  lo = min8(lo, load(at(p, s0)))
  hi = max8(hi, load(at(p, s0 + hiGap)))
  when taps > 2:
    lo = min8(lo, load(at(p, s1)))
    hi = max8(hi, load(at(p, s1 + hiGap)))
  when taps > 3:
    lo = min8(lo, load(at(p, s2)))
    hi = max8(hi, load(at(p, s2 + hiGap)))

proc widenRow[taps: static int, raw: static bool](src: pointer, s: Level, n: int) =
  ## Cada saída cobre `taps` janelas da entrada. `raw`: a entrada são os pixels.
  const hiGap = if raw: 0 else: gap
  let (s0, s1, s2) = (s.shift[0], s.shift[1], s.shift[2])
  let dst = addr tmp
  eachVec(x, n):
    widest(taps, hiGap, at(src, x), lo, hi)
    store(at(dst, x), lo)
    store(at(dst, x + gap), hi)

proc finishRow[taps: static int, raw: static bool](src: pointer, s: Level,
    slot, before, tail, dst: pointer, w: int) =
  ## Último nível horizontal, junto com o passo vertical de van Herk.
  const hiGap = if raw: 0 else: gap
  let (s0, s1, s2) = (s.shift[0], s.shift[1], s.shift[2])
  let cur = addr acc
  eachVec(x, w):
    widest(taps, hiGap, at(src, x), lo, hi)
    store(at(slot, x), lo)
    store(at(slot, x + gap), hi)
    lo = min8(lo, load(at(before, x)))
    hi = max8(hi, load(at(before, x + gap)))
    store(at(cur, x), lo)
    store(at(cur, x + gap), hi)
    lo = min8(lo, load(at(tail, x)))
    hi = max8(hi, load(at(tail, x + gap)))
    store(at(dst, x), sub8(hi, lo))

template dispatch(level: Level, raw: bool, call: untyped) =
  template pick(k: static int) =
    if raw: call(k, true) else: call(k, false)
  case level.taps
  of 2: pick(2)
  of 3: pick(3)
  else: pick(4)

proc closeBlock(bottom: pointer, n, w: int) =
  ## Troca n linhas do anel, de `bottom` para cima, pelos extremos acumulados.
  var x = 0
  while x < w:
    var
      lo = set8(-1)
      hi = zero()
      p = at(bottom, x)
    template step(k: int) =
      let q = at(p, -k * rowPair)
      lo = min8(lo, load(q))
      hi = max8(hi, load(at(q, gap)))
      store(q, lo)
      store(at(q, gap), hi)
    for i in 1 .. n div 4:
      unroll(k, 4): step(k)
      p = at(p, -4 * rowPair)
    for i in 1 .. n mod 4:
      step(0)
      p = at(p, -rowPair)
    x += 32

proc plan(n: int, levels: var array[maxLevels, Level]): int =
  ## Fatores de 2 a 4 com produto >= n e menor número de instruções.
  var best = high(int)
  var taps: array[maxLevels, int]
  for a in 2 .. 4:
    for b in 1 .. 4:
      for c in 1 .. 4:
        for d in 1 .. 4:
          if a * b * c * d >= n:
            let cost = 2 * (a + b + c + d) +
              3 * (ord(b > 1) + ord(c > 1) + ord(d > 1))
            if cost < best:
              best = cost
              taps = [a, b, c, d]
  var reach = 1
  for k in taps:
    if k > 1:
      let next = min(reach * k, n)
      levels[result].taps = k
      for j in 1 .. 3: levels[result].shift[j - 1] = min(j * reach, next - reach)
      reach = next
      inc result

proc localContrast*(w, h, r: int) =
  if r == 0:
    for y in 0 ..< h:
      let p = reserve(w)
      readExact(p, w)
      zeroMem(p, w)
      commit(w)
    return
  let
    n = 2 * r + 1
    cap = min(h, srcBytes div w)
    none = at(addr neutral, 0)
  template slotAt(s: int): pointer = at(addr arena[ringStart], s * rowPair)
  for x in 0 ..< gap: neutral[x] = 255
  var levels {.noinit.}: array[maxLevels, Level]
  let depth = plan(n, levels)

  # t = j + r numera as linhas de modo que a janela de y cubra t em y .. y+2r
  let lastT = h - 1 + r
  for j in 0 ..< h:
    let i = j mod cap
    if i == 0: readExact(addr arena[srcStart], min(cap, h - j) * w)
    let p = addr arena[srcStart + i * w]
    # replica as pontas: a janela recortada já contém o pixel da borda, logo os
    # extremos não mudam. À direita os bytes são de linhas futuras: restaura.
    let
      right = at(p, w)
      keep0 = load(right)
      keep1 = load(at(right, 32))
      a = set8(cint(cast[int8](p[])))
      b = set8(cint(cast[int8](cast[Bytes](p)[w - 1])))
    store(at(p, -64), a)
    store(at(p, -32), a)
    store(right, b)
    store(at(right, 32), b)

    var src = at(p, -r)
    var len = 1
    for l in 0 ..< depth - 1:
      len *= levels[l].taps
      template call(k: static int, raw: static bool) =
        widenRow[k, raw](src, levels[l], w + n - len)
      dispatch(levels[l], l == 0, call)
      src = at(addr tmp, 0)
    let
      t = j + r
      slot = t mod n
      emits = t >= n - 1         # existe a linha de saída y = t - (n-1)
      tail = if t < n or slot == n - 1: none
             else: slotAt(max(slot + 1, if t < n + r: r else: 0))
      dst = if emits: reserve(w) else: at(addr scratch, 0)
      before = if slot == 0 or j == 0: none else: at(addr acc, 0)
    template call(k: static int, raw: static bool) =
      finishRow[k, raw](src, levels[depth - 1], slotAt(slot), before, tail, dst, w)
    dispatch(levels[depth - 1], depth == 1, call)
    if emits: commit(w)
    store(right, keep0)
    store(at(right, 32), keep1)
    if slot == n - 1 or t == lastT:
      closeBlock(slotAt(slot), slot + 1 - (if t < n: r else: 0), w)

  # linhas cuja janela passa do fim da imagem
  for y in max(0, h - r) ..< h:
    let
      top = max(y, r)
      s = slotAt(top mod n)
      rest = if top div n == lastT div n: none else: at(addr acc, 0)
      dst = reserve(w)
    eachVec(x, w):
      let hi = max8(load(at(s, x + gap)), load(at(rest, x + gap)))
      let lo = min8(load(at(s, x)), load(at(rest, x)))
      store(at(dst, x), sub8(hi, lo))
    commit(w)
