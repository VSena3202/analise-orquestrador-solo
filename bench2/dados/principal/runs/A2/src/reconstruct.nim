## Operação 1: reconstrução de linhas filtradas.
##
## Filtros 0, 1 e 2 são vetorizados por linha. Linhas de filtro 3 e 4 têm
## dependência serial, então até 32 delas avançam juntas em frente de onda: a
## faixa i do vetor processa a coluna t-i no passo t, quando A, B e C já são
## conhecidos. O vizinho superior de cada faixa é sempre
##   (saída da faixa anterior, se encadeada) + (linha aditiva),
## onde a linha aditiva é uma linha já pronta ou a soma dos resíduos das linhas
## de filtro 2 intercaladas, que são concluídas depois da onda.

import simd, io

const
  Lanes = 32
  Cap = 96                      # linhas mantidas em cada anel
  Pad = 32

type
  Wave = object
    n: int                      # faixas usadas
    res: array[Lanes, int]      # resíduos
    above: array[Lanes, int]    # linha aditiva
    dst: array[Lanes, int]      # saída
    chain: array[Lanes, uint8]  # 255 quando depende da faixa anterior
    isAvg: array[Lanes, uint8]  # 255 no filtro 3
    started: array[2*Lanes, uint8]
    pair: array[16, uint16]     # 0x0101 em cada palavra

var wv: Wave

proc addRow(dst, a, b, w: int) =
  var x = 0
  while x + 128 <= w:
    unroll4(k): store(dst + x + 32*k, add8(load(a + x + 32*k), load(b + x + 32*k)))
    x += 128
  while x < w:
    store(dst + x, add8(load(a + x), load(b + x)))
    x += 32

proc prefixRow(dst, src, w: int) =
  let
    # Multiplicar por 0x0101 soma cada byte ao seguinte dentro da palavra. O
    # fator vem da memória para o compilador não o trocar por três instruções.
    pair = load(cast[int](addr wv.pair))
    # Replica o último byte de cada metade sobre a metade seguinte.
    spread2 = setr64(0x0505FFFF0101FFFF, 0x0D0DFFFF0909FFFF,
                     0x0505FFFF0101FFFF, 0x0D0DFFFF0909FFFF)
    spread4 = setr64(cast[clonglong](0x03030303FFFFFFFF'u64), cast[clonglong](0x0B0B0B0BFFFFFFFF'u64),
                     cast[clonglong](0x03030303FFFFFFFF'u64), cast[clonglong](0x0B0B0B0BFFFFFFFF'u64))
    spread8 = setr64(-1, 0x0707070707070707, -1, 0x0707070707070707)
    last = set8(cchar(15))
  var carry = zero()
  var x = 0
  template step(o: int) =
    var v = mullo16(load(src + x + o), pair)
    v = add8(v, shuf8(v, spread2))
    v = add8(v, shuf8(v, spread4))
    v = add8(v, shuf8(v, spread8))
    # Faixa alta recebe o total da baixa; ambas recebem o acumulado anterior.
    v = add8(v, shuf8(perm2(v, v, 0x08), last))
    v = add8(v, carry)
    store(dst + x + o, v)
    carry = shuf8(perm2(v, v, 0x11), last)
  while x + 64 <= w:
    step(0)
    step(32)
    x += 64
  while x < w:
    step(0)
    x += 32

proc runWave(base, d, w: int, mixed, hasAvg, hasPaeth: static bool) =
  ## `mixed` falso: todas as faixas estão encadeadas e só a primeira usa
  ## `above`. Grava o vetor de cada passo em d.
  var ri, ai: array[4, array[8, int32]]
  for k in 0 ..< 4:
    for j in 0 ..< 8:
      let lane = 4*k + (j and 3) + (if j >= 4: 16 else: 0)
      ri[k][j] = int32(wv.res[lane] - lane - base)
      ai[k][j] = int32(wv.above[lane] - lane - base)
  let
    r0 = load(cast[int](addr ri[0]))
    r1 = load(cast[int](addr ri[1]))
    r2 = load(cast[int](addr ri[2]))
    r3 = load(cast[int](addr ri[3]))
    a0 = load(cast[int](addr ai[0]))
    a1 = load(cast[int](addr ai[1]))
    a2 = load(cast[int](addr ai[2]))
    a3 = load(cast[int](addr ai[3]))
    chain = load(cast[int](addr wv.chain))
    isAvg = load(cast[int](addr wv.isAvg))
    first = wv.above[0]
    steps = (w + Lanes - 1 + 3) and not 3
  var
    p = zero()                  # saída do passo anterior: A
    c = zero()                  # B do passo anterior: C
    t = 0

  template step(k: static int, res, add: V, prologue: static bool) =
    var b: V
    when mixed:
      b = add8(alignr(p, perm2(p, p, 0x08), 15) and chain, add)
    else:
      b = alignr(p, perm2(load(first + t + k - 31), p, 0x21), 15)
    when prologue:
      let on = load(cast[int](addr wv.started) + Lanes - 1 - (t + k))
      b = b and on
    let
      lo = minu8(p, b)
      hi = maxu8(p, b)
    var pred: V
    when hasPaeth:
      # C fora de (lo, hi) escolhe o extremo oposto. Dentro, com d1 = hi-C e
      # d2 = C-lo, C só vence se nenhuma distância for o dobro da outra; nos
      # empates vence o extremo (A ou B), como pede o contrato.
      let
        d1 = subsu8(hi, c)
        d2 = subsu8(c, lo)
        nearHi = eq8(subsu8(d2, subsu8(d1, d2)), zero())
        nearLo = eq8(subsu8(d1, subsu8(d2, d1)), zero())
      pred = blendv(blendv(c, hi, nearHi), lo, nearLo)
      when hasAvg:
        pred = blendv(pred, avgu8(lo, subsu8(hi, set8(cchar(1)))), isAvg)
    else:
      # piso((A+B)/2) = teto((lo + (hi-1))/2), e hi = 0 implica lo = 0.
      pred = avgu8(lo, subsu8(hi, set8(cchar(1))))
    p = add8(pred, res)
    when prologue: p = p and on
    c = b
    store(d + 32*(t + k), p)

  template group(prologue: static bool) =
    let
      g0 = gather(base + t, r0)
      g1 = gather(base + t, r1)
      g2 = gather(base + t, r2)
      g3 = gather(base + t, r3)
    transpose4(g0, g1, g2, g3, e0, e1, e2, e3)
    when mixed:
      let
        h0 = gather(base + t, a0)
        h1 = gather(base + t, a1)
        h2 = gather(base + t, a2)
        h3 = gather(base + t, a3)
      transpose4(h0, h1, h2, h3, f0, f1, f2, f3)
      step(0, e0, f0, prologue)
      step(1, e1, f1, prologue)
      step(2, e2, f2, prologue)
      step(3, e3, f3, prologue)
    else:
      step(0, e0, e0, prologue)
      step(1, e1, e1, prologue)
      step(2, e2, e2, prologue)
      step(3, e3, e3, prologue)

  while t < Lanes and t < steps:
    block: group(true)
    t += 4
  while t < steps:
    block: group(false)
    t += 4

proc unskew(d, w: int) =
  ## Transpõe a onda gravada em d de volta para as linhas de saída.
  let
    i0 = stepIndex(32)
    i1 = stepIndex(32, 128)
    i2 = stepIndex(32, 256)
    i3 = stepIndex(32, 384)
  var i = 0
  while i < wv.n:
    var
      q = d + 32*i + i
      o0 = wv.dst[i]
      o1 = wv.dst[i+1] - 1
      o2 = wv.dst[i+2] - 2
      o3 = wv.dst[i+3] - 3
      x = 0
    while x < w:
      let
        g0 = gather(q, i0)
        g1 = gather(q, i1)
        g2 = gather(q, i2)
        g3 = gather(q, i3)
      transpose4(g0, g1, g2, g3, c0, c1, c2, c3)
      store(o0 + x, c0)
      store(o1 + x, c1)
      store(o2 + x, c2)
      store(o3 + x, c3)
      q += 1024
      x += 32
    # As linhas 1..3 do grupo ficam até 3 colunas atrasadas em relação à 0.
    for k in 1 .. 3:
      for c in x - k ..< w:
        byteAt(wv.dst[i+k] + c) = byteAt(d + 32*(i + k + c) + i + k)
    i += 4

proc reconstruct*(w, h: int) =
  let
    si = w + 1
    s = ((w + 31) and not 31) + 2*Pad
    base = arena(64 + Cap*si + 64 + (Cap + 2)*s + Pad + 32*(w + 96))
    inp = base + 64
    outp = inp + Cap*si + 64 + Pad
    zeros = outp + Cap*s
    dummy = zeros + s
    d = dummy + s
  fill(zeros - Pad, s, 0)
  for i in 0 ..< Lanes: wv.started[i] = 255
  for i in 0 ..< 16: wv.pair[i] = 0x0101

  var
    y = 0                       # próxima linha a reconstruir
    got = 0                     # linhas já lidas
    deferred: array[Cap, int32]

  while y < h:
    # A linha y-1 precisa continuar no anel, daí Cap-1.
    while got < h and got - y < Cap - 1:
      let
        slot = got mod Cap
        n = min(min(h - got, Cap - 1 - (got - y)), Cap - slot)
      readExact(inp + slot*si, n*si)
      got += n

    var
      j = y
      lanes = 0
      nd = 0
      avgs = 0
      mixed = false
      known = true              # a linha acima já está pronta
      above = if y == 0: zeros else: outp + ((y - 1) mod Cap)*s
      slot = y mod Cap
    # Com `known` falso, `above` é a linha aditiva sobre a última faixa.
    while j < got:
      let
        src = inp + slot*si + 1
        dst = outp + slot*s
        f = byteAt(src - 1)
      case f
      of 0:
        copyRow(dst, src, w)
        known = true
        above = dst
      of 1:
        prefixRow(dst, src, w)
        known = true
        above = dst
      of 2:
        if known:
          addRow(dst, src, above, w)
          above = dst
        else:
          deferred[nd] = int32(slot)
          inc nd
          if above == zeros: above = src
          else:
            addRow(dst, src, above, w)
            above = dst
      else:
        if lanes == Lanes: break
        wv.res[lanes] = src
        wv.dst[lanes] = dst
        wv.above[lanes] = above
        wv.chain[lanes] = if known: 0 else: 255
        wv.isAvg[lanes] = if f == 3: 255 else: 0
        if f == 3: inc avgs
        if lanes > 0 and (known or above != zeros): mixed = true
        inc lanes
        known = false
        above = zeros
      inc j
      inc slot
      if slot == Cap: slot = 0

    if lanes > 0:
      wv.n = lanes
      for i in lanes ..< Lanes:
        wv.res[i] = zeros
        wv.above[i] = zeros
        wv.dst[i] = dummy
        wv.chain[i] = 0
        wv.isAvg[i] = 0
      if mixed:
        if avgs == 0: runWave(base, d, w, true, false, true)
        elif avgs == lanes: runWave(base, d, w, true, true, false)
        else: runWave(base, d, w, true, true, true)
      else:
        if avgs == 0: runWave(base, d, w, false, false, true)
        elif avgs == lanes: runWave(base, d, w, false, true, false)
        else: runWave(base, d, w, false, true, true)
      unskew(d, w)
      for i in 0 ..< nd:
        let k = int(deferred[i])
        addRow(outp + k*s, inp + k*si + 1, outp + (if k == 0: Cap - 1 else: k - 1)*s, w)

    let
      s0 = y mod Cap
      n0 = min(j - y, Cap - s0)
    writeRows(outp + s0*s, s, w, n0)
    writeRows(outp, s, w, j - y - n0)
    y = j
