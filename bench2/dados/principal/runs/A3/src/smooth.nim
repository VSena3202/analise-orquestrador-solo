## Operação 2: média da janela recortada, metade para cima.
##
## Para cada linha recebida calcula-se d = linha nova - linha que sai, sua soma
## prefixada P (módulo 2^16) e D(x) = P(x+r) - P(x-r-1), a variação da soma da janela
## (|D| <= 127*255 cabe em 16 bits). S(x,y) += D(x). Colunas pares e ímpares ficam em
## vetores separados, o que halva o prefixo e dispensa reempacotamento.
##
## Divisão exata: r <= 7 mantém S em 16 bits e usa multiplicação alta; r >= 8 mantém S
## como os bits de um float B+S em [2^23, 2^24), com B ~ múltiplo de n, e um único FMA
## produz o quociente arredondado. Bordas dividem por n variável em float.
import simd, rowio, smallmean

const
  Group = 8
  Batch = 16
  Half = (48 + 1024 + 64) * 2      # bytes de um plano (pares ou ímpares) de P
  PStride = 2 * Half
  PLeft = 48 * 2
  OutStride = 2048 + 32
  MaxSmall = 7

type
  Mode = enum
    mSteady                        # janela cheia
    mRamp                          # recorte só vertical
    mSide                          # recorte só lateral: 1/n tabelado por coluna
    mCorner                        # ambos: divisão explícita
  Ctx = object
    e1, e0, o1, o0: Bytes          # P(x+r) e P(x-r-1) para x par e ímpar
    state, dst: Bytes
    cols: Bytes                    # float32: colunas presentes, na ordem das fases
    recs: Bytes                    # float32: 1/(w * cols)
    base: int                      # viés de S nas fases 0, 1 e 3 (ou o meio n)
    base2: int                     # viés de S na fase 2
    m: int                         # base div n (base2 div n = m-1), ou multiplicador
    rec: float32
    shift: int
    rows: array[Group, int]        # linhas presentes por saída

proc prefix(news, olds: array[Group, Bytes], dst: Bytes, blocks: int) {.noinline.} =
  ## Para cada linha j do grupo, com dst avançado de j*PStride: dst[k] = P(2k), dst[Half + k] = P(2k+1), em palavras de 16 bits.
  let
    ones = set1x8(cchar(1))
    dup = set1x32(addLowWord)
    s1 = bytes16x2([128'u8, 128, 128, 128, 2, 3, 2, 3, 128, 128, 128, 128, 10, 11, 10, 11])
    s2 = bytes16x2([128'u8, 128, 128, 128, 128, 128, 128, 128, 6, 7, 6, 7, 6, 7, 6, 7])
    s3 = bytes16x2([14'u8, 15, 14, 15, 14, 15, 14, 15, 14, 15, 14, 15, 14, 15, 14, 15])
  let hiByte = set1x16(shiftHighByte)
  let len = blocks * 32
  for j in 0..<Group:
    let (new, old, dst) = (news[j], olds[j], dst +! (j * PStride))
    var
      x = 0
      carry = zero256()
      tot = zero256()
      odd = zero256()
    template step(o: static int) =
      let negOdd = sub16(mulhi16u(hiByte, load(old +! x +! o)), mulhi16u(hiByte, load(new +! x +! o)))
      var t = mullo32(sub16(maddubs(load(new +! x +! o), ones),
                            maddubs(load(old +! x +! o), ones)), dup)
      t = add16(t, shuffle8(t, s1))
      t = add16(t, shuffle8(t, s2))
      let cur = shuffle8(t, s3)
      carry = add16(add16(carry, tot), perm2x128(tot, cur, 0x21))
      tot = cur
      odd = add16(t, carry)
      store(dst +! x +! (o + Half), odd)
      store(dst +! x +! o, add16(odd, negOdd))
    while x + 224 < len:
      unroll(i, 0, 7): step(i * 32)
      x += 256
    while x < len:
      step(0)
      x += 32
    let last = permq(shuffle8(odd, s3), 0xFF)
    unroll(i, 0, 2):
      store(dst +! x +! (i * 32), last)
      store(dst +! x +! (i * 32 + Half), last)

proc reciprocalUp(n: int): float32 =
  ## Menor float acima de 1/n: empates (n par) sobem e nenhum outro caso muda.
  let exact = 1.0 / float(n)
  result = float32(exact)
  if float(result) <= exact: result = cast[float32](cast[uint32](result) + 1)

template horner(q0, q1, q2, q3: M256i): M256i =
  add32(sll32(add32(sll32(add32(sll32(q3, 8), q2), 8), q1), 8), q0)

template quotients(t0, t1, t2, t3, r0, r1, r2, r3: M256, a1, a3: M256): M256i =
  ## Quatro quocientes de 8 bits por dword, com um FMA cada. O FMA arredonda ao
  ## inteiro porque o resultado fica em [2^23, 2^24). O parcial da fase ímpar,
  ## deslocado 8 bits, já é o float 2^23 + 256*q + const (o 0x4B do expoente vem da
  ## própria constante a1/a3) e serve de parcela para a fase par. As constantes das
  ## duas metades se cancelam módulo 2^32 na soma final.
  add32(castSi(fmaddPs(t0, r0, castPs(sll32(castSi(fmaddPs(t1, r1, a1)), 8)))),
        sll32(castSi(fmaddPs(t2, r2, castPs(sll32(castSi(fmaddPs(t3, r3, a3)), 8)))), 16))

const
  Two23 = 8388608
  Expo = Two23 + 0x4B0000         # o byte 0x4B sobe ao expoente no deslocamento
  High = 0x1B500                  # 0xB500 + 0x4B00 = 2^16

proc blocks32[M: static Mode](c: ptr Ctx, first, last: int) {.noinline.} =
  let
    evenWord = set1x32(1)
    fb = set1ps(cfloat(-c.base))
    fb2 = set1ps(cfloat(-c.base2))
    quarter = set1ps(0.25)
    recN = set1ps(c.rec)
    a1 = set1ps(cfloat(when M == mSteady: Expo + (65536 - c.m) div 256 - c.m
                       else: Expo))
    a3 = set1ps(cfloat(when M == mSteady: Expo + (High - c.m) div 256 - c.m
                       else: Expo + High div 256))
    (e1, e0, o1, o0) = (c.e1, c.e0, c.o1, c.o0)
    (state, dst, cols, recs) = (c.state, c.dst, c.cols, c.recs)
  var rowK {.noinit.}: array[Group, M256]
  when M == mRamp:
    for j in 0..<Group: rowK[j] = set1ps(reciprocalUp(c.rows[j]))
  elif M == mCorner:
    for j in 0..<Group: rowK[j] = set1ps(cfloat(c.rows[j]))
  var x = first * 32
  let stop = last * 32
  while x < stop:
    let st = state +! (x * 4)
    var
      s0 = load(st)
      s1 = load(st +! 32)
      s2 = load(st +! 64)
      s3 = load(st +! 96)
    template output(j: static int) =
      when M == mSteady:
        let q = quotients(castPs(s0), castPs(s1), castPs(s2), castPs(s3),
                          recN, recN, recN, recN, a1, a3)
      else:
        let
          t0 = addPs(castPs(s0), fb)
          t1 = addPs(castPs(s1), fb)
          t2 = addPs(castPs(s2), fb2)
          t3 = addPs(castPs(s3), fb)
        when M == mRamp:
          let q = quotients(t0, t1, t2, t3, rowK[j], rowK[j], rowK[j], rowK[j], a1, a3)
        elif M == mSide:
          template rc(p: static int): M256 = castPs(load(recs +! (x * 4) +! (p * 32)))
          let q = quotients(t0, t1, t2, t3, rc(0), rc(1), rc(2), rc(3), a1, a3)
        else:
          template quot(t: M256, p: static int): M256i =
            cvtRound(divPs(addPs(t, quarter),
                           mulPs(rowK[j], castPs(load(cols +! (x * 4) +! (p * 32))))))
          let q = horner(quot(t0, 0), quot(t1, 1), quot(t2, 2), quot(t3, 3))
      store(dst +! x +! (j * OutStride), q)
    unroll(j, 0, Group - 1):
      let
        de = sub16(load(e1 +! x +! (j * PStride)), load(e0 +! x +! (j * PStride)))
        dq = sub16(load(o1 +! x +! (j * PStride)), load(o0 +! x +! (j * PStride)))
      s0 = add32(s0, madd16(de, evenWord))
      s2 = add32(s2, sra32(de, 16))
      s1 = add32(s1, madd16(dq, evenWord))
      s3 = add32(s3, sra32(dq, 16))
      output(j)
    store(st, s0)
    store(st +! 32, s1)
    store(st +! 64, s2)
    store(st +! 96, s3)
    x += 32

proc blocks16[M: static Mode](c: ptr Ctx, first, last: int) {.noinline.} =
  let
    mul = set1x16(cast[cshort](uint16(c.m)))
    cnt = cvtsi32(cint(c.shift))
    lowWord = set1x32(0xFFFF)
    unbias = set1ps(cfloat(0.25 - float(c.base)))
    (e1, e0, o1, o0) = (c.e1, c.e0, c.o1, c.o0)
    (state, dst, cols) = (c.state, c.dst, c.cols)
  var rows {.noinit.}: array[Group, M256]
  for j in 0..<Group: rows[j] = set1ps(cfloat(c.rows[j]))
  var x = first * 32
  let stop = last * 32
  while x < stop:
    var
      se = load(state +! (x * 2))
      so = load(state +! (x * 2) +! 32)
    unroll(j, 0, Group - 1):
      se = add16(se, sub16(load(e1 +! x +! (j * PStride)), load(e0 +! x +! (j * PStride))))
      so = add16(so, sub16(load(o1 +! x +! (j * PStride)), load(o0 +! x +! (j * PStride))))
      when M == mSteady:
        let q = srlv16(mulhi16u(se, mul), cnt) or sll16(srlv16(mulhi16u(so, mul), cnt), 8)
      else:
        template quot(s: M256i, p: static int): M256i =
          cvtRound(divPs(addPs(cvtPs(s), unbias),
                         mulPs(rows[j], castPs(load(cols +! (x * 4) +! (p * 32))))))
        let q = horner(quot(se and lowWord, 0), quot(so and lowWord, 1),
                       quot(srl32(se, 16), 2), quot(srl32(so, 16), 3))
      store(dst +! x +! (j * OutStride), q)
    store(state +! (x * 2), se)
    store(state +! (x * 2) +! 32, so)
    x += 32

proc chooseBias(c: var Ctx, n: int) =
  ## Acha vieses B e quocientes m com arred((B+S) * rec) = m + arred(S/n) para todo S.
  ## Os empates mais próximos ficam a half/n de um inteiro e o erro é linear em S,
  ## então basta limitar o erro em S = 0 e S = 255n; os produtos (24 x 24 bits) são
  ## exatos em float64. A junção dos bytes pede m = 0 (mod 256) e m2 = m - 1.
  let lowest = Two23 div n
  c.rec = float32(1.0 / float(n))
  for attempt in 0..1:
    let rec = float(c.rec)
    let slack = 0.5 - float(n shr 1) * rec
    template valid(m: int, base: var int): bool =
      base = int(float(m) / rec + 0.5)
      base >= Two23 and base + 256 * n < 2 * Two23 and
        abs(float(base) * rec - float(m)) < slack and
        abs(float(base + 255 * n) * rec - float(m + 255)) < slack
    c.m = (lowest + 255) and not 255
    while c.m <= 2 * lowest:
      if valid(c.m, c.base) and valid(c.m - 1, c.base2): return
      c.m += 256
    c.rec = cast[float32](cast[uint32](c.rec) + 1)
  die()                         # inalcançável: conferido para r = 8..63

proc smooth*(width, h, r: int) =
  if r in 1..5 and width > 2 * r and h > 2 * r:
    smallMean(width, h, r)
    return
  let
    w = 2 * r + 1
    n = w * w
    small = r <= MaxSmall
    blocks = (width + 31) shr 5
    stride = blocks * 32
    slots = min(h, w + Batch + 3)
    colsOff = PStride * Group + Batch * OutStride
    recsOff = colsOff + stride * 4
    stateOff = recsOff + stride * 4
    ringOff = stateOff + stride * 4
    zeroOff = ringOff + slots * stride
    size = zeroOff + stride
    mem = cast[Bytes](mapMem(size))
    dst = mem +! (PStride * Group)
    ring = mem +! ringOff
    zeros = mem +! zeroOff
    pw = mem +! PLeft
  template rowPtr(i: int): Bytes = ring +! ((i mod slots) * stride)
  var have = 0
  template need(upTo: int) =
    ## Garante as linhas [0, upTo) lidas, adiantando até completar um lote.
    if have < min(upTo, h):
      let goal = min(upTo + Batch - Group, h)
      let k = goal - have
      for i in 0..<k: setRow(i, rowPtr(have + i), width)
      readIov(k, width)
      have = goal
  if r == 0:
    var y = 0
    while y < h:
      let k = min(Batch, h - y)
      readRows(dst, OutStride, width, k)
      writeRows(dst, OutStride, width, k)
      y += k
    unmapMem(mem, size)
    return
  var c: Ctx
  c.state = mem +! stateOff
  c.cols = mem +! colsOff
  c.recs = mem +! recsOff
  if small:
    c.base = n shr 1
    if r == 1: c.m = 7282
    else:
      # maior precisão possível em 16 bits: teto(2^(16+s)/n)
      while (1 shl (17 + c.shift)) div n < 65535: inc c.shift
      c.m = ((1 shl (16 + c.shift)) + n - 1) div n
  else:
    chooseBias(c, n)
  let half = r shr 1
  template at(odd: bool, k: int): Bytes =
    pw +! ((if odd: Half else: 0) + 2 * k)
  if (r and 1) == 0:
    c.e1 = at(false, half)
    c.e0 = at(true, -half - 1)
    c.o1 = at(true, half)
    c.o0 = at(false, -half)
  else:
    c.e1 = at(true, half)
    c.e0 = at(false, -half - 1)
    c.o1 = at(false, half + 1)
    c.o0 = at(true, -half - 1)
  # Blocos inteiramente sem recorte horizontal: [lo, hi)
  var lo = (r + 31) shr 5
  var hi = if width > r: (width - r) shr 5 else: 0
  if hi <= lo:
    lo = blocks
    hi = blocks
  block:
    let cols = cast[ptr UncheckedArray[float32]](c.cols)
    let recs = cast[ptr UncheckedArray[float32]](c.recs)
    let full = castSi(set1ps(cfloat(w)))
    if small:
      for b in lo..<hi:
        unroll(p, 0, 3): store(c.cols +! (b * 128 + p * 32), full)
    template side(b: int) =
      for i in 0..31:
        let x = b * 32 + i
        let k = max(1, min(x + r, width - 1) - max(x - r, 0) + 1)
        let at = b * 32 + ((i and 3) shl 3) + (i shr 2)
        cols[at] = float32(k)
        recs[at] = reciprocalUp(k * w)
    for b in 0..<lo: side(b)
    for b in hi..<blocks: side(b)
  # Estado da saída fictícia y = -1: soma das linhas 0..r-1.
  need(min(r + Group, h))
  block:
    # sums ocupa a área de saída, ainda livre, com zeros dos dois lados
    let sums = cast[ptr UncheckedArray[uint16]](dst +! 256)
    let k = min(r, h)
    var x = 0
    while x < width:
      var s = zero256()
      var p = ring +! x
      var i = k
      while i >= 4:
        unroll(j, 0, 3): s = add16(s, cvtu8x16(load16(p +! (j * stride))))
        p = p +! (4 * stride)
        i -= 4
      while i > 0:
        s = add16(s, cvtu8x16(load16(p)))
        p = p +! stride
        dec i
      store(addr sums[x], s)
      x += 16
    let extra = if small: 0 else: c.base2 - c.base
    var sum = c.base + (if small: 0 else: 0x4B000000 - Two23)
    for i in 0..<r: sum += int(sums[i])
    var lead = dst +! (256 + 2 * r)
    let back = -2 * (2 * r + 1)
    template next(i: static int): int =
      sum += int(cast[ptr uint16](lead +! (2 * i))[])
      sum -= int(cast[ptr uint16](lead +! back +! (2 * i))[])
      sum
    for b in 0..<blocks:
      let st = c.state
      if small:
        let q = cast[ptr UncheckedArray[uint16]](st +! (b * 64))
        for i in 0..15:
          q[i] = uint16(next(0))
          q[i + 16] = uint16(next(1))
          lead = lead +! 4
      else:
        let q = cast[ptr UncheckedArray[uint32]](st +! (b * 128))
        for i in 0..7:
          q[i] = uint32(next(0))
          q[i + 8] = uint32(next(1))
          q[i + 16] = uint32(next(2) + extra)
          q[i + 24] = uint32(next(3))
          lead = lead +! 8
    zeroRow(dst, 256 + 2 * width)
  var y = 0
  var filled = 0
  while y < h:
    need(y + r + Group)
    var steady = true
    var news, olds {.noinit.}: array[Group, Bytes]
    for j in 0..<Group:
      let
        yy = y + j
        inc = yy + r
        outg = yy - r - 1
      news[j] = if inc < h: rowPtr(inc) else: zeros
      olds[j] = if outg >= 0 and outg < h: rowPtr(outg) else: zeros
      c.rows[j] = max(1, min(inc, h - 1) - max(yy - r, 0) + 1)
      if c.rows[j] != w: steady = false
    prefix(news, olds, pw, blocks)
    c.dst = dst +! (filled * OutStride)
    if small:
      blocks16[mCorner](addr c, 0, lo)
      if steady: blocks16[mSteady](addr c, lo, hi)
      else: blocks16[mCorner](addr c, lo, hi)
      blocks16[mCorner](addr c, hi, blocks)
    elif steady:
      blocks32[mSide](addr c, 0, lo)
      blocks32[mSteady](addr c, lo, hi)
      blocks32[mSide](addr c, hi, blocks)
    else:
      blocks32[mCorner](addr c, 0, lo)
      blocks32[mCorner](addr c, hi, blocks)
      for j in 0..<Group: c.rows[j] *= w
      blocks32[mRamp](addr c, lo, hi)
    let k = min(Group, h - y)
    y += k
    filled += k
    if filled == Batch or y == h:
      writeRows(dst, OutStride, width, filled)
      filled = 0
  unmapMem(mem, size)
