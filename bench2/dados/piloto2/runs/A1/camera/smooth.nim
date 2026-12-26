## Operação 2: média da janela recortada, empates para cima.
##
## A cada linha y calcula-se a soma de prefixos, módulo 2^16, da diferença
## entre a linha que entra e a que sai da janela. Prefixos são guardados em dois
## planos (x par e x ímpar): só os pares exigem propagação, 32 pixels por vetor
## de 16 palavras. Raio até 7: a soma da janela cabe em 16 bits e a divisão é
## inteira por multiplicação. Raio maior: soma em 32 bits e recíproco float.
import simd, bio
{.localPassC: "-mavx2".}

const
  left = 40                      ## folga de índices negativos dos planos
  words = maxSide div 2 + left + 96
  quads = maxSide div 4 + 16
  tieUp = 1'f32 + 1 / 8388608    ## 1 + 2^-23; ver README
  ringStart = 64

type
  Plane = array[words, uint16]
  Quad = array[4, array[quads, int32]]
  QuadF = array[4, array[quads, float32]]

var
  pe, po: Plane                  ## prefixos: pe[left+i]=P[2i], po[left+i]=P[2i+1]
  bias, mulA, mulB: array[2, Plane]
  sums: Quad                     ## plano x mod 4, posição x div 4
  inv, widths, oddNum: QuadF
  colSum: array[maxSide + 64, uint16]
  blank: array[maxSide + 64, uint8]
  magicAdd, magicA, magicB: array[16, uint16]

let interleave = block:           ## devolve os planos à ordem dos pixels
  var a: array[32, uint8]
  for i in 0 ..< 32: a[i] = uint8((i mod 4) * 4 + (i mod 16) div 4)
  a

template w16(p: var Plane, i: int): pointer = addr p[left + i]

proc prefixRow[accumulate: static bool](new, old: pointer, w: int) =
  let
    ones = set8(1)
    top = set16(0x0F0E)
  var carry, prev = zero()
  eachVec(x, w):
    let
      n = loadOnce(at(new, x))
      o = loadOnce(at(old, x))
      odd = sub16(shr16(n, 8), shr16(o, 8))
    var d = sub16(madd8(n, ones), madd8(o, ones))
    d = add16(d, shlLane(d, 2))
    d = add16(d, shlLane(d, 4))
    d = add16(d, shlLane(d, 8))
    let t = shuffle(d, top)
    carry = add16(add16(carry, prev), perm2(prev, t, 0x21))
    prev = t
    let
      even = add16(d, carry)
      mid = sub16(even, odd)
      e = at(w16(pe, 1), x)
      m = at(w16(po, 0), x)
    when accumulate:
      store(e, add16(even, load(e)))
      store(m, add16(mid, load(m)))
    else:
      store(e, even)
      store(m, mid)
  # recorte à direita: P[x] = P[w] para x > w
  let
    total = if (w and 1) == 0: pe[left + w div 2] else: po[left + w div 2]
    fill = set16(cint(cast[int16](total)))
  unroll(i, 3):
    store(w16(pe, w div 2 + 1 + 16 * i), fill)
    store(w16(po, (w + 1) div 2 + 16 * i), fill)

type Taps = object               ## P[x+r+1] e P[x-r] para x par e x ímpar
  hiE, loE, hiO, loO: pointer

proc taps(r: int): Taps =
  let k = r div 2
  if (r and 1) == 0:
    Taps(hiE: w16(po, k), loE: w16(pe, -k), hiO: w16(pe, k + 1), loO: w16(po, -k))
  else:
    Taps(hiE: w16(pe, k + 1), loE: w16(po, -k - 1),
         hiO: w16(po, k + 1), loO: w16(pe, -k))

proc emitSmall(dst: pointer, t: Taps, w: int) =
  let (hiE, loE, hiO, loO) = (t.hiE, t.loE, t.hiO, t.loO)
  eachVec(x, w):
    template mean(hi, lo: pointer, p: int): V =
      let s = sub16(load(at(hi, x)), load(at(lo, x)))
      mulhi16(mulhi16(add16(s, load(at(addr bias[p], x))),
                      load(at(addr mulA[p], x))), load(at(addr mulB[p], x)))
    let e = mean(hiE, loE, 0)
    let o = mean(hiO, loO, 1)
    store(at(dst, x), e or shl16(o, 8))

proc emitLarge(dst: pointer, t: Taps, w: int) =
  let (hiE, loE, hiO, loO) = (t.hiE, t.loE, t.hiO, t.loO)
  let
    takeEven = set32(1)
    order = load(unsafeAddr interleave[0])
  eachVec(x, w):
    let
      he = sub16(load(at(hiE, x)), load(at(loE, x)))
      ho = sub16(load(at(hiO, x)), load(at(loO, x)))
    template mean(delta: V, p: int): V =
      let cell = at(addr sums[p], x)
      let s = add32(delta, load(cell))
      store(cell, s)
      roundI(mulF(toF(s), loadF(cast[ptr float32](at(addr inv[p], x)))))
    let
      q0 = mean(madd16(he, takeEven), 0)
      q1 = mean(madd16(ho, takeEven), 1)
      q2 = mean(sar32(he, 16), 2)
      q3 = mean(sar32(ho, 16), 3)
    store(at(dst, x),
      shuffle(packus16(packs32(q0, q1), packs32(q2, q3)), order))

proc setMagic(n, d: int) =
  ## Constantes tais que (s + add)*a/2^16*b/2^16 = piso((s + d/2)/d)
  ## para todo s <= 255d, com 3 <= d <= 225.
  var s = 0
  while (2 shl s) <= d: inc s
  var a, extra: int
  if (1 shl s) == d:
    dec s
    a = 1 shl 15
  else:
    let p = 1 shl (16 + s)
    a = (p + d - 1) div d
    if (255 * d + d div 2) * (a * d - p) >= p:
      dec a
      extra = 1
  magicAdd[n] = uint16(d div 2 + extra)
  magicA[n] = uint16(a)
  magicB[n] = uint16(1 shl (16 - s))

template span(x, r, w: int): int = min(x + r, w - 1) - max(x - r, 0) + 1

proc smallTables(w, r, rows: int) =
  for n in min(r + 1, w) .. min(2 * r + 1, w): setMagic(n, n * rows)
  var x = 0
  while x < w:
    if x >= r and x + 32 <= w - r:
      let n = 2 * r + 1
      let v = [set16(cint(magicAdd[n])), set16(cint(cast[int16](magicA[n]))),
               set16(cint(cast[int16](magicB[n])))]
      unroll(p, 2):
        store(at(addr bias[p], x), v[0])
        store(at(addr mulA[p], x), v[1])
        store(at(addr mulB[p], x), v[2])
    else:
      for i in x ..< min(x + 32, w):
        let n = span(i, r, w)
        bias[i and 1][i shr 1] = magicAdd[n]
        mulA[i and 1][i shr 1] = magicA[n]
        mulB[i and 1][i shr 1] = magicB[n]
    x += 32

proc largeTables(w, r, rows: int) =
  let
    fr = setF(cfloat(rows))
    n = min(2 * r + 1, w) * rows
    num = if (n and 1) == 0: tieUp else: 1'f32
    inner = setF(cfloat(num / float32(n)))
    up = setF(tieUp)
  var x = 0
  while x < w:
    template cell(a: QuadF, p: int): ptr float32 =
      cast[ptr float32](at(addr a[p], x))
    if x >= r and x + 32 <= w - r:
      unroll(p, 4): storeF(cell(inv, p), inner)
    else:
      unroll(p, 4):
        let top = if (rows and 1) == 0: up else: loadF(cell(oddNum, p))
        storeF(cell(inv, p), divF(top, mulF(loadF(cell(widths, p)), fr)))
    x += 32

proc smooth*(w, h, r: int) =
  if r == 0:                     # janela de um pixel: identidade
    for y in 0 ..< h:
      readExact(reserve(w), w)
      commit(w)
    return
  let
    cap = min(h, (1 shl 20) div w)
    small = r <= 7 and min(r + 1, w) * min(r + 1, h) >= 3
    tp = taps(r)
  template row(y: int): pointer = addr arena[ringStart + (y mod cap) * w]
  var got = 0
  proc need(y, oldest: int) =    # garante a linha y sem perder a `oldest`
    while got <= y:
      let slot = got mod cap
      let n = min(min(h - got, cap - slot), cap - (got - oldest))
      readExact(addr arena[ringStart + slot * w], n * w)
      got += n

  # estado inicial: janela da linha -1, ou seja, linhas 0 .. r-1
  zeroMem(addr colSum[0], sizeof(colSum))
  for y in 0 ..< min(r, h):
    need(y, 0)
    let p = row(y)
    eachVec(x, w):
      let c = at(addr colSum[0], 2 * x)
      store(c, add16(loadU8as16(at(p, x)), load(c)))
      store(at(c, 32), add16(loadU8as16(at(p, x + 16)), load(at(c, 32))))
  zeroMem(addr pe[0], left * 2 + 2)
  zeroMem(addr po[0], left * 2)
  if small:
    var acc = 0'u16
    for x in 1 .. w + r + 1:
      if x <= w: acc += colSum[x - 1]
      if (x and 1) == 0: pe[left + x div 2] = acc
      else: po[left + x div 2] = acc
  else:
    var acc = 0'i32
    for x in 0 ..< min(r, w): acc += int32(colSum[x])
    for x in 0 ..< w:
      if x + r < w: acc += int32(colSum[x + r])
      if x > r: acc -= int32(colSum[x - r - 1])
      sums[x and 3][x shr 2] = acc
      let n = span(x, r, w)
      widths[x and 3][x shr 2] = float32(n)
      oddNum[x and 3][x shr 2] = if (n and 1) == 0: tieUp else: 1'f32

  var tableRows = 0
  for y in 0 ..< h:
    let
      hasNew = y + r < h
      hasOld = y > r
      rows = span(y, r, h)
    if hasNew: need(y + r, max(0, y - r - 1))
    let dst = reserve(w)
    let new = if hasNew: row(y + r) else: at(addr blank[0], 0)
    let old = if hasOld: row(y - r - 1) else: at(addr blank[0], 0)
    if small:
      if rows != tableRows: smallTables(w, r, rows)
      if hasNew or hasOld: prefixRow[true](new, old, w)
      emitSmall(dst, tp, w)
    else:
      if rows != tableRows: largeTables(w, r, rows)
      prefixRow[false](new, old, w)
      emitLarge(dst, tp, w)
    tableRows = rows
    commit(w)
