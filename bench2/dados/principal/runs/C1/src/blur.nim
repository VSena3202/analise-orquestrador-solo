## Operação 2: média da janela recortada, metade para cima.
##
## H(x,y) = soma horizontal da janela, sempre <= 127*255, cabe em 16 bits. Só a diferença
## H(nova) - H(antiga) entra em cada linha:
##  * r <= 7: a soma 2D cabe em 16 bits e a divisão é um produto por recíproco exato;
##  * r >= 8: guardam-se quociente q e resto R com S + n div 2 = q*n + R. A variação de q é
##    estimada por um recíproco truncado, que erra no máximo 1 para baixo, e corrigida
##    pelo resto exato módulo 2^16.
## A linha é varrida em blocos de 32; blocos inteiramente internos usam constantes e os
## blocos que tocam as bordas usam vetores por coluna.
import std/bitops
import simd, ioutil

const
  LaneW = 2048 + 224             # palavras por vetor auxiliar; fixo para virar deslocamento
  Fuse = 4                       # linhas do regime permanente tratadas por passada
  Stride = 2048 + 32             # passo fixo das linhas de entrada e saída, idem
  InRows = 12                    # linhas por leitura, múltiplo de Fuse
  OutRows = 16                   # linhas por escrita, >= 2 * Fuse
  Pad = 16                       # margem zerada de cada lado das linhas de entrada

type
  Ctx = object
    w, h, r: int
    xa, xb: int                  # [xa, xb) é a faixa interna, múltipla de 32
    aux: Words                   # vetores auxiliares, ver as faixas abaixo
    ea: int                      # expoente dos recíprocos em rw
    shift: int                   # deslocamento do recíproco da faixa interna (r <= 7)

# Faixas de LaneW palavras em aux. As marcadas com (*) são parâmetros por coluna e só valem
# fora da faixa interna [xa, xb).
template ww(c: Ctx): Words = c.aux                        # contagem horizontal
template n(c: Ctx): Words = c.aux +! LaneW                # (*) divisor
template inv(c: Ctx): Words = c.aux +! 2 * LaneW          # (*) recíproco
template post(c: Ctx): Words = c.aux +! 3 * LaneW         # (*) r <= 7: segundo fator
template dh(c: Ctx): Words = c.aux +! 4 * LaneW           # (*) r <= 7: variação de n div 2
template base(c: Ctx): Words = c.aux +! 3 * LaneW         # (*) r >= 8: ver largeParams
template lim(c: Ctx): Words = c.aux +! 4 * LaneW          # (*) idem
template fix(c: Ctx): Words = c.aux +! 5 * LaneW          # (*) idem
template rw(c: Ctx): Words = c.aux +! 6 * LaneW           # (*) recíproco de ww
template state(c: Ctx): Words = c.aux +! 7 * LaneW            # soma (r <= 7) ou resto
template col(c: Ctx): Words = c.aux +! 8 * LaneW          # somas por coluna da linha 0
template pre(c: Ctx): Words = c.aux +! (9 * LaneW + 64)   # Fuse faixas de prefixos
const Lanes = 9 + Fuse

# ---------------------------------------------------------------- somas horizontais

template spread(p: Bytes): M256i = perm64(load(p), 0x94)
template sum4(v: M256i): M256i = mpsad(v, zero(), 0)
template sum8(v: M256i): M256i = add16(mpsad(v, zero(), 0), mpsad(v, zero(), 0x24))

template direct(R: static int, b: Bytes): M256i =
  ## Soma das 2R+1 amostras centradas em b[0..15], para R de 1 a 6.
  when R == 1:
    sub16(sum4(spread(b +! -1)), zx8to16(load128(b +! 2)))
  elif R == 2:
    add16(sum4(spread(b +! -2)), zx8to16(load128(b +! 2)))
  elif R == 3:
    sub16(sum8(spread(b +! -3)), zx8to16(load128(b +! 4)))
  elif R == 4:
    add16(sum8(spread(b +! -4)), zx8to16(load128(b +! 4)))
  elif R == 5:
    sub16(add16(sum8(spread(b +! -5)), sum4(spread(b +! 3))), zx8to16(load128(b +! 6)))
  else:
    add16(add16(sum8(spread(b +! -6)), sum4(spread(b +! 2))), zx8to16(load128(b +! 6)))

proc prefix(b: Bytes, pre: Words, w: int) =
  ## pre[x] = b[0] + ... + b[x] mod 2^16; pre[x < 0] = 0 já está gravado.
  var
    acc = zero()
    prev = zero()
    x = 0
  template step(d: int) =
    let s8 = sum8(spread(b +! (x + d - 7)))
    acc = add16(acc, add16(s8, perm128(prev, s8, 0x21)))
    prev = s8
    store(pre +! (x + d), acc)
  while x + 64 < w:
    step(0)
    step(16)
    step(32)
    step(48)
    step(64)
    step(80)
    step(96)
    step(112)
    x += 128
  while x < w:
    step(0)
    step(16)
    step(32)
    step(48)
    x += 64
  let last = set16(pre[w - 1])
  store(pre +! w, last)
  store(pre +! (w + 16), last)
  store(pre +! (w + 32), last)
  store(pre +! (w + 48), last)

template hsum(R: static int, r: int, b: Bytes, pre: Words, x: int): M256i =
  when R in 1 .. 6: direct(R, b +! x)
  else: sub16(load(pre +! (x + r)), load(pre +! (x - r - 1)))

proc hrow(R: static int, r: int, b: Bytes, pre, dst: Words, w: int) =
  when R == 0: prefix(b, pre, w)
  var x = 0
  template one(d: int) = store(dst +! (x + d), hsum(R, r, b, pre, x + d))
  while x + 48 < w:
    one(0)
    one(16)
    one(32)
    one(48)
    x += 64
  while x < w:
    one(0)
    x += 16

template dispatchR(r: int, call: untyped) =
  ## R = 0 significa "raio em tempo de execução, via prefixos".
  case r
  of 1: (block: (const R {.inject.} = 1; call))
  of 2: (block: (const R {.inject.} = 2; call))
  of 3: (block: (const R {.inject.} = 3; call))
  of 4: (block: (const R {.inject.} = 4; call))
  of 5: (block: (const R {.inject.} = 5; call))
  of 6: (block: (const R {.inject.} = 6; call))
  else: (block: (const R {.inject.} = 0; call))

# ---------------------------------------------------------------- parâmetros da divisão

proc shiftFor(n: int): int {.inline.} =
  ## Maior k com ceil(2^(16+k)/n) < 2^16, para n >= 2.
  fastLog2(max(n - 1, 1))

template edges(c: Ctx, step: int, body: untyped) =
  ## Executa body para cada bloco de colunas fora da faixa interna.
  var x {.inject.} = 0
  while x < c.w:
    if x == c.xa and c.xb > c.xa:
      x = c.xb
      continue
    body
    x += step

# Para n = w*h com w, h em 2..15, ceil(2^(16+k)/n) divide exatamente toda soma possível,
# exceto quando n = 196: ali vale floor((S+1) * floor(2^(16+k)/n) / 2^(16+k)). O +1 entra
# no arredondamento já embutido em S. Verificado em tests/check_division.py.
proc halfOf(n: int): int {.inline.} = n div 2 + ord(n == 196)
proc recipOf(n, k: int): uint16 {.inline.} =
  uint16(((1 shl (16 + k)) + (if n == 196: 0 else: n - 1)) div n)

proc smallParams(c: var Ctx, hh: int) =
  ## Recíproco exato: floor(S/n) = (S*inv >> 16) * post >> 16, com post = 2^(16-k).
  c.shift = shiftFor((2 * c.r + 1) * hh)
  edges(c, 32):
    for i in x ..< x + 32:
      let n = int(c.ww[i]) * hh
      if i > x and c.ww[i] == c.ww[i - 1]:
        c.n[i] = c.n[i - 1]; c.inv[i] = c.inv[i - 1]; c.post[i] = c.post[i - 1]
      else:
        let k = shiftFor(n)
        c.n[i] = uint16(n)
        c.inv[i] = recipOf(n, k)
        c.post[i] = uint16(1 shl (16 - k))

template recip(n: M256i, scale: cfloat): M256i =
  ## floor(scale/n) por faixa de 16 bits; exato, pois n < 2^14 e scale <= 2^17.
  let sc = set1ps(scale)
  perm64(packus32(cvttps(divps(sc, cvtps(zx16to32(low128(n))))),
                  cvttps(divps(sc, cvtps(zx16to32(extract128(n, 1)))))), 0xD8)

proc biasFor(hh: int): int {.inline.} = (255 + hh) div hh   # K*n >= 256*w

proc largeParams(c: var Ctx, hh, prevH: int, halved: static bool) =
  ## Constantes por coluna para a altura hh da janela, vinda da altura prevH.
  ## halved: base = K*n + (n div 2 - nAnterior div 2) - 1, lim = n-2, fix = 1-n.
  ## Senão:  base = K*n, lim = n-1, fix = (K-1)*n.
  let
    vh = set16(uint16(hh))
    vp = set16(uint16(prevH))
    k = set16(uint16(biasFor(hh)))
    one = set16(1)
  # Na variante halved basta um recíproco por baixo: com rw = 2^(16+ea)/ww e
  # rh = 2^(16+eb)/hh truncados, (rw*rh >> 16) >> (ea+eb-1) fica menos de 1 + 2^-13 abaixo
  # de 2^17/n quando n é grande, e com n pequeno a folga é ampla (ver README).
  let
    eb = shiftFor(hh)
    sh = c.ea + eb - 1
    vsh = cvtsi128(cint(max(sh, 0)))
    rh = set16(uint16((1 shl (16 + eb)) div hh))
  edges(c, 16):
    let
      ww = load(c.ww +! x)
      n = mullo16(ww, vh)
      kn = mullo16(n, k)
      n1 = sub16(n, one)
    store(c.n +! x, n)
    when halved:
      if sh >= 0: store(c.inv +! x, srl16(mulhi16(load(c.rw +! x), rh), vsh))
      else: store(c.inv +! x, recip(n, 131072))
      let dh = sub16(srli16(n, 1), srli16(mullo16(ww, vp), 1))
      store(c.base +! x, sub16(add16(kn, dh), one))
      store(c.lim +! x, sub16(n1, one))
      store(c.fix +! x, sub16(zero(), n1))
    else:
      store(c.inv +! x, recip(n, 65536))
      store(c.base +! x, kn)
      store(c.lim +! x, n1)
      store(c.fix +! x, sub16(kn, n))

# ---------------------------------------------------------------- r <= 7

template divideSmall(v: M256i, mid: static bool, o: int): M256i =
  when mid: srl16(mulhi16(v, midInv), midShift)
  else: mulhi16(mulhi16(v, load(c.inv +! (x + o))), load(c.post +! (x + o)))

template smallSetup(hh: int) {.dirty.} =
  let
    s = c.state
    midN = (2 * c.r + 1) * hh
    midInv = set16(recipOf(midN, c.shift))
    midShift = cvtsi128(cint(c.shift))

template sweep(c: Ctx, body: untyped) =
  ## Percorre a linha em blocos de 32 pixels, cada um com duas metades de 16 palavras.
  ## Sem desenrolar: assim o GCC endereça todos os vetores com um único índice.
  var x {.inject.} = 0
  template run(limit: int, isMid: static bool) =
    while x < limit:
      block:
        const mid {.inject.} = isMid
        body
      x += 32
  if c.xb > c.xa:
    run(c.xa, false)
    run(c.xb, true)
  run(c.w, false)

template joined(lo, hi: M256i): M256i = perm64(packus16(lo, hi), 0xD8)

proc smallSteady(R, K: static int, c: var Ctx, b: Bytes,
                 slots: array[Fuse, Words], outp: Bytes) =
  ## Entram e saem K linhas; n não muda.
  smallSetup(2 * c.r + 1)
  let
    r = c.r
    (d0, d1, d2, d3) = (slots[0], slots[1], slots[2], slots[3])
  sweep(c):
    var s0 = load(s +! x)
    var s1 = load(s +! (x + 16))
    template half(j, o: static int, v: M256i): M256i =
      block:
        let sl = (when j == 0: d0 elif j == 1: d1 elif j == 2: d2 else: d3)
        let hnew = hsum(R, r, b +! j * Stride, c.pre +! j * LaneW, x + o)
        v = add16(v, sub16(hnew, load(sl +! (x + o))))
        store(sl +! (x + o), hnew)
        divideSmall(v, mid, o)
    template row(j: static int) =
      block:
        let lo = half(j, 0, s0)
        let hi = half(j, 16, s1)
        store(outp +! (j * Stride + x), joined(lo, hi))
    row(0)
    when K == Fuse:
      row(1)
      row(2)
      row(3)
    store(s +! x, s0)
    store(s +! (x + 16), s1)

proc smallResize(grow: static bool, c: var Ctx, slot: Words, outp: Bytes, hh, dhMid: int) =
  ## A janela ganha (grow) ou perde uma linha.
  smallSetup(hh)
  let midDh = set16(cast[uint16](int16(dhMid)))
  sweep(c):
    template half(o: static int): M256i =
      block:
        let
          v0 = add16(load(s +! (x + o)), (when mid: midDh else: load(c.dh +! (x + o))))
          v = (when grow: add16(v0, load(slot +! (x + o))) else: sub16(v0, load(slot +! (x + o))))
        store(s +! (x + o), v)
        divideSmall(v, mid, o)
    let lo = half(0)
    let hi = half(16)
    store(outp +! x, joined(lo, hi))

proc setHalfDelta(c: var Ctx, hh, prevH: int) =
  edges(c, 32):
    for i in x ..< x + 32:
      let ww = int(c.ww[i])
      c.dh[i] = cast[uint16](int16(halfOf(ww * hh) - halfOf(ww * prevH)))

# ---------------------------------------------------------------- r >= 8

proc steadyLarge(halved: static bool, K: static int, c: var Ctx, slots: array[Fuse, Words],
                 prevQ, outp: Bytes) =
  ## Entram e saem K linhas; n não muda. Se halved for falso, s guarda R + K*n.
  let
    s = c.state
    hh = 2 * c.r + 1
    n = hh * hh
    k = biasFor(hh)
    kn = k * n
    vk = set8(uint8(k))
    preHi = c.pre +! c.r
    preLo = c.pre +! (-c.r - 1)
    (d0, d1, d2, d3) = (slots[0], slots[1], slots[2], slots[3])
    (cn, cinv, cbase, clim, cfix) = (c.n, c.inv, c.base, c.lim, c.fix)
    one = set16(1)
    midN = set16(uint16(n))
    midInv = set16(uint16((when halved: 131072 else: 65536) div n))
    midBase = set16(uint16(when halved: kn - 1 else: kn))
    midLim = set16(uint16(when halved: n - 2 else: n - 1))
    midFix = set16(cast[uint16](int16(when halved: 1 - n else: kn - n)))
  sweep(c):
    var s0 = load(s +! x)
    var s1 = load(s +! (x + 16))
    var q = load(prevQ +! x)
    template half(j, o: static int, st: M256i): M256i =
      block:
        let
          sl = (when j == 0: d0 elif j == 1: d1 elif j == 2: d2 else: d3)
          hnew = sub16(load(preHi +! (x + j * LaneW + o)), load(preLo +! (x + j * LaneW + o)))
        template colInv(): M256i = (when mid: midInv else: load(cinv +! (x + o)))
        template colN(): M256i = (when mid: midN else: load(cn +! (x + o)))
        template colBase(): M256i = (when mid: midBase else: load(cbase +! (x + o)))
        template colLim(): M256i = (when mid: midLim else: load(clim +! (x + o)))
        template colFix(): M256i = (when mid: midFix else: load(cfix +! (x + o)))
        when halved:
          let
            a = add16(hnew, st)
            y = sub16(colBase(), load(sl +! (x + o)))
            dq = mulhi16(avg16(a, y), colInv())
            rem = sub16(add16(a, y), mullo16(dq, colN()))        # resto - 1
        else:
          let
            v = add16(sub16(hnew, load(sl +! (x + o))), st)
            dq = mulhi16(v, colInv())
            rem = sub16(v, mullo16(dq, colN()))
        store(sl +! (x + o), hnew)
        let m = cmpgt16(rem, colLim())
        st = add16(rem, blendv8((when halved: one else: colBase()), colFix(), m))
        sub16(dq, m)
    template row(j: static int) =
      block:
        let lo = half(j, 0, s0)
        let hi = half(j, 16, s1)
        q = sub8(add8(joined(lo, hi), q), vk)
        store(outp +! (j * Stride + x), q)
    row(0)
    when K == Fuse:
      row(1)
      row(2)
      row(3)
    store(s +! x, s0)
    store(s +! (x + 16), s1)

proc resizeLarge(grow: static bool, c: var Ctx, slot: Words, prevQ, outp: Bytes,
                 hh, dhMid: int) =
  ## A janela ganha (grow) ou perde uma linha; o divisor passa a n = ww*hh.
  ## Usa sempre a estimativa pela metade, válida para qualquer n >= 4.
  let
    s = c.state
    ws = 2 * c.r + 1
    n = ws * hh
    k = biasFor(hh)
    vk = set8(uint8(k))
    (cw, cn, cinv, cbase, clim, cfix) = (c.ww, c.n, c.inv, c.base, c.lim, c.fix)
    one = set16(1)
    midW = set16(uint16(ws))
    midN = set16(uint16(n))
    midInv = set16(uint16(131072 div n))
    midBase = set16(uint16(k * n + dhMid - 1))
    midLim = set16(uint16(n - 2))
    midFix = set16(cast[uint16](int16(1 - n)))
  sweep(c):
    template half(o: static int): M256i =
      block:
        let
          q = zx8to16(load128(prevQ +! (x + o)))
          qw = mullo16(q, (when mid: midW else: load(cw +! (x + o))))
          bs = (when mid: midBase else: load(cbase +! (x + o)))
        when grow:
          let
            a = add16(load(slot +! (x + o)), load(s +! (x + o)))
            y = sub16(bs, qw)
        else:
          let
            a = add16(qw, load(s +! (x + o)))
            y = sub16(bs, load(slot +! (x + o)))
        let
          dq = mulhi16(avg16(a, y), (when mid: midInv else: load(cinv +! (x + o))))
          rem = sub16(add16(a, y), mullo16(dq, (when mid: midN else: load(cn +! (x + o)))))
          m = cmpgt16(rem, (when mid: midLim else: load(clim +! (x + o))))
          fx = blendv8(one, (when mid: midFix else: load(cfix +! (x + o))), m)
        store(s +! (x + o), add16(rem, fx))
        sub16(dq, m)
    let lo = half(0)
    let hi = half(16)
    store(outp +! x, sub8(add8(joined(lo, hi), load(prevQ +! x)), vk))

proc shiftBias(c: Ctx, add: static bool) =
  ## Converte s entre R e R + K*n na entrada e na saída do regime permanente.
  let hh = 2 * c.r + 1
  let kh = set16(uint16(biasFor(hh) * hh))
  var x = 0
  while x < c.w:
    let v = mullo16(load(c.ww +! x), kh)
    store(c.state +! x, when add: add16(load(c.state +! x), v) else: sub16(load(c.state +! x), v))
    x += 16

# ---------------------------------------------------------------- quadros

proc firstRow(c: Ctx, sums: ptr UncheckedArray[int32], outp: Bytes, hh: int, small: bool) =
  ## Divide as somas da linha 0 e inicia o estado. Aqui n nunca é 196 com r <= 7, pois
  ## hh <= 8 e ww <= 15. sums pode coincidir com outp, que ocupa menos.
  ## O quociente em ponto flutuante é exato: soma < 2^24 e n < 2^14.
  let vh = set32(int32(hh))
  let keep = set32(if small: 0 else: -1)
  template part(x: int, t, q: untyped) =
    let n = mullo32(zx16to32(load128(c.ww +! x)), vh)
    let t = add32(load(addr sums[x]), srli32(n, 1))
    let q = cvttps(divps(cvtps(t), cvtps(n)))
    let t2 {.inject.} = sub32(t, mullo32(q, n) and keep)
  var x = 0
  while x < c.w:
    var a {.noinit.}, b {.noinit.}, qa {.noinit.}, qb {.noinit.}: M256i
    block:
      part(x, t, q)
      a = t2
      qa = q
    block:
      part(x + 8, t, q)
      b = t2
      qb = q
    store(c.state +! x, perm64(packus32(a, b), 0xD8))
    let q16 = perm64(packus32(qa, qb), 0xD8)
    store128(outp +! x, low128(perm64(packus16(q16, q16), 0xD8)))
    x += 16

proc copyFrame(w, h: int) =
  const Chunk = 65536
  let mem = arena(Chunk)
  var left = w * h
  while left > 0:
    let n = min(left, Chunk)
    readExact(mem, n)
    writeAll(mem, n)
    left -= n

proc lineFrame(len, r: int) =
  ## Imagens com uma só linha ou coluna: soma deslizante escalar.
  let src = arena(2 * len)
  let dst = src +! len
  readExact(src, len)
  var sum, cnt = 0
  for i in 0 ..< min(r, len):
    sum += int(src[i])
    inc cnt
  for i in 0 ..< len:
    if i + r < len:
      sum += int(src[i + r])
      inc cnt
    if i - r - 1 >= 0:
      sum -= int(src[i - r - 1])
      dec cnt
    dst[i] = uint8((sum + cnt div 2) div cnt)
  writeAll(dst, len)

proc blurFrame*(w, h, r: int) =
  if r == 0:
    copyFrame(w, h)
    return
  if w == 1 or h == 1:
    lineFrame(w * h, r)
    return
  let
    small = r <= 7
    halved = r >= 47                      # acima disso K*n + R + D não cabe em 16 bits
    side = 2 * r + 1
    lanes = roundUp(w, 32)
    slots = min(side, h)
    ring = cast[Words](arena(slots * lanes * 2))
    aux = cast[Words](scratch(Lanes * LaneW * 2 + (InRows + OutRows) * Stride + 128))
    inBuf = cast[Bytes](aux +! Lanes * LaneW) +! Pad
    outBuf = inBuf +! InRows * Stride
  var c: Ctx
  c.w = w; c.h = h; c.r = r
  c.aux = aux
  c.xa = roundUp(r, 32)
  c.xb = c.xa + max(0, w - r - c.xa) div 32 * 32
  for i in 0 ..< Fuse: fill(c.pre +! (i * LaneW - 64), 128, zero())
  for i in 0 ..< InRows:
    store128(inBuf +! (i * Stride - Pad), low128(zero()))
    store128(inBuf +! (i * Stride + w), low128(zero()))
  fill(c.ww, lanes * 2, set16(uint16(min(side, w))))
  for x in 0 ..< min(r, lanes): c.ww[x] = uint16(min(x + r, w - 1) + 1)
  for x in max(min(r, lanes), w - r) ..< lanes:
    c.ww[x] = uint16(max(1, min(x + r, w - 1) - x + r + 1))

  if not small:
    c.ea = shiftFor(int(min(c.ww[0], c.ww[w - 1])))
    edges(c, 1):
      c.rw[x] = uint16((1 shl (16 + c.ea)) div int(c.ww[x]))

  var
    inRow, inCount = 0
    inLeft = h
  template nextLine(): Bytes =
    if inRow == inCount:
      # O regime permanente começa após side linhas; a primeira leitura o alinha a Fuse.
      inCount = min(if inLeft == h: InRows - Fuse + side mod Fuse else: InRows, inLeft)
      readRows(inBuf, Stride, w, inCount)
      inLeft -= inCount
      inRow = 0
    inc inRow
    inBuf +! (inRow - 1) * Stride
  template slot(y: int): Words = ring +! (y mod slots) * lanes
  var outRow = 0
  template curOut(): Bytes = outBuf +! outRow * Stride
  template flushOut() =
    if outRow > 0: writeRows(outBuf, Stride, w, outRow)
    outRow = 0

  # Linha 0: somas por coluna em 16 bits, depois janela horizontal escalar.
  var hh = min(r, h - 1) + 1
  fill(c.col, lanes * 2, zero())
  for y in 0 ..< hh:
    let line = nextLine()
    var x = 0
    template one(d: int) =
      store(c.col +! (x + d), add16(load(c.col +! (x + d)), zx8to16(load128(line +! (x + d)))))
    while x + 48 < w:
      one(0)
      one(16)
      one(32)
      one(48)
      x += 64
    while x < w:
      one(0)
      x += 16
    dispatchR(r):
      hrow(R, r, line, c.pre, slot(y), w)
  block:
    let col = c.col
    let sums = cast[ptr UncheckedArray[int32]](outBuf)     # ainda sem uso como saída
    var sum = 0'i32
    let head = min(r, w)
    for x in 0 ..< head: sum += int32(col[x])
    if w <= side:
      for x in 0 ..< w:
        if x + r < w: sum += int32(col[x + r])
        if x > r: sum -= int32(col[x - r - 1])
        sums[x] = sum
    else:
      for x in 0 .. r:
        sum += int32(col[x + r])
        sums[x] = sum
      for x in r + 1 ..< w - r:
        sum += int32(col[x + r]) - int32(col[x - r - 1])
        sums[x] = sum
      for x in w - r ..< w:
        sum -= int32(col[x - r - 1])
        sums[x] = sum
    firstRow(c, sums, curOut(), hh, small)
  var prevQ = curOut()
  inc outRow

  var
    ready = false                         # parâmetros por coluna válidos para o regime
    biased = false
  var y = 1
  while y < h:
    let
      adds = y + r < h
      drops = y - r - 1 >= 0
    if outRow + Fuse > OutRows: flushOut()
    let o = curOut()
    var count = 1
    if adds and drops:
      if not ready:
        ready = true
        if small: smallParams(c, hh)
        elif halved: largeParams(c, hh, hh, true)
        else:
          largeParams(c, hh, hh, false)
          shiftBias(c, true)
          biased = true
      let line = nextLine()
      if inRow + Fuse - 1 <= inCount:
        count = Fuse
        inRow += Fuse - 1
      var slots {.noinit.}: array[Fuse, Words]
      for j in 0 ..< Fuse: slots[j] = slot(y + r + j)
      if r >= 7:
        for j in 0 ..< count: prefix(line +! j * Stride, c.pre +! j * LaneW, w)
      template go(K: static int) =
        if small:
          dispatchR(r):
            smallSteady(R, K, c, line, slots, o)
        elif halved: steadyLarge(true, K, c, slots, prevQ, o)
        else: steadyLarge(false, K, c, slots, prevQ, o)
      if count == Fuse: go(Fuse)
      else: go(1)
    elif adds or drops:
      if biased:
        shiftBias(c, false)
        biased = false
      let old = hh
      let sl = slot(if adds: y + r else: y - r - 1)
      if adds:
        dispatchR(r):
          hrow(R, r, nextLine(), c.pre, sl, w)
        inc hh
      else: dec hh
      let dhMid = (side * hh) div 2 - (side * old) div 2
      if small:
        smallParams(c, hh)
        setHalfDelta(c, hh, old)
        if adds: smallResize(true, c, sl, o, hh, dhMid)
        else: smallResize(false, c, sl, o, hh, dhMid)
      else:
        largeParams(c, hh, old, true)
        if adds: resizeLarge(true, c, sl, prevQ, o, hh, dhMid)
        else: resizeLarge(false, c, sl, prevQ, o, hh, dhMid)
      ready = false
    else:
      var x = 0
      while x < w:
        store(o +! x, load(prevQ +! x))
        x += 32
    outRow += count
    y += count
    prevQ = curOut() +! -Stride
  flushOut()
