## Desfiltro PNG (bpp = 1) em AVX2: frente de onda de 32 linhas.
## Na faixa, a linha i processa x = t - i no passo t: A é o vetor do passo anterior,
## B o mesmo vetor deslocado uma linha, C o B do passo anterior.
import io, simd

# sem ivopts o GCC não cria um ponteiro por linha nas transposições
{.localPassC: "-fno-ivopts".}

const
  Lanes = 32
  Block = 16      ## passos por bloco (transposição 16x16 em cada metade)
  Pad = 128       ## folga para leituras e escritas fora da linha

type Frame = object
  inp, outp, top: uint   ## linha 0 da entrada (byte de filtro), da saída, linha acima
  w, stride: int
  mA, mB, mC, mAvg: M256i

# 0xFF nos 32 primeiros bytes: load em 31-t habilita as faixas i <= t
var validTab: array[64, uint8]

template V(p: uint): pointer = cast[pointer](p)

template byteAt(p: uint): var uint8 = cast[ptr uint8](p)[]

template shuffle16(s, d: untyped) =
  ## Um estágio da rede; quatro estágios transpõem 16x16 bytes por metade.
  let
    `d 0` {.inject.} = mm256_unpacklo_epi8(`s 0`, `s 8`)
    `d 1` {.inject.} = mm256_unpackhi_epi8(`s 0`, `s 8`)
    `d 2` {.inject.} = mm256_unpacklo_epi8(`s 1`, `s 9`)
    `d 3` {.inject.} = mm256_unpackhi_epi8(`s 1`, `s 9`)
    `d 4` {.inject.} = mm256_unpacklo_epi8(`s 2`, `s 10`)
    `d 5` {.inject.} = mm256_unpackhi_epi8(`s 2`, `s 10`)
    `d 6` {.inject.} = mm256_unpacklo_epi8(`s 3`, `s 11`)
    `d 7` {.inject.} = mm256_unpackhi_epi8(`s 3`, `s 11`)
    `d 8` {.inject.} = mm256_unpacklo_epi8(`s 4`, `s 12`)
    `d 9` {.inject.} = mm256_unpackhi_epi8(`s 4`, `s 12`)
    `d 10` {.inject.} = mm256_unpacklo_epi8(`s 5`, `s 13`)
    `d 11` {.inject.} = mm256_unpackhi_epi8(`s 5`, `s 13`)
    `d 12` {.inject.} = mm256_unpacklo_epi8(`s 6`, `s 14`)
    `d 13` {.inject.} = mm256_unpackhi_epi8(`s 6`, `s 14`)
    `d 14` {.inject.} = mm256_unpacklo_epi8(`s 7`, `s 15`)
    `d 15` {.inject.} = mm256_unpackhi_epi8(`s 7`, `s 15`)

template each16(body: untyped) =
  body(0); body(1); body(2); body(3); body(4); body(5); body(6); body(7)
  body(8); body(9); body(10); body(11); body(12); body(13); body(14); body(15)

template transpose(get, put: untyped) =
  block:
    let
      a0 {.inject.} = get(0)
      a1 {.inject.} = get(1)
      a2 {.inject.} = get(2)
      a3 {.inject.} = get(3)
      a4 {.inject.} = get(4)
      a5 {.inject.} = get(5)
      a6 {.inject.} = get(6)
      a7 {.inject.} = get(7)
      a8 {.inject.} = get(8)
      a9 {.inject.} = get(9)
      a10 {.inject.} = get(10)
      a11 {.inject.} = get(11)
      a12 {.inject.} = get(12)
      a13 {.inject.} = get(13)
      a14 {.inject.} = get(14)
      a15 {.inject.} = get(15)
    shuffle16(a, b)
    shuffle16(b, c)
    shuffle16(c, d)
    shuffle16(d, e)
    put(0, e0); put(1, e1); put(2, e2); put(3, e3)
    put(4, e4); put(5, e5); put(6, e6); put(7, e7)
    put(8, e8); put(9, e9); put(10, e10); put(11, e11)
    put(12, e12); put(13, e13); put(14, e14); put(15, e15)

proc wave[HasAvg, HasPaeth, Masked: static[bool]](f: ptr Frame) =
  var
    tin {.noinit, align(32).}: array[Block * Lanes, uint8]
    tout {.noinit, align(32).}: array[Block * Lanes, uint8]
  let
    mA = f.mA
    mB = f.mB
    mC = f.mC
    mAvg = f.mAvg
    one = mm256_set1_epi8(1)
    w = uint(f.w)
    outStep = uint(f.stride - 1)
    w3 {.inject.} = w * 3
    w5 {.inject.} = w * 5
    w7 {.inject.} = w * 7
    outStep3 {.inject.} = outStep * 3
    outStep5 {.inject.} = outStep * 5
    outStep7 {.inject.} = outStep * 7
    validP = cast[uint](addr validTab[0]) + 31
    blocks = (f.w + Lanes - 1 + Block - 1) div Block
  var
    prev = mm256_setzero_si256()
    prevB = mm256_setzero_si256()
    topP = f.top - 31
    src = f.inp + 1
    dst = f.outp

  # linha j = base do grupo de 8 + múltiplo ímpar ou escalado: cabe no endereçamento
  template row(g, s: uint, j: static[int]): uint =
    when (j and 7) == 0: g
    elif (j and 7) == 1: g + s
    elif (j and 7) == 2: g + s * 2
    elif (j and 7) == 3: g + `s 3`
    elif (j and 7) == 4: g + s * 4
    elif (j and 7) == 5: g + `s 5`
    elif (j and 7) == 6: g + `s 3` * 2
    else: g + `s 7`
  template loadRow(j: static[int]): M256i =
    block:
      when j < 8:
        let
          p = row(src, w, j)
          q = row(src2, w, j)
      else:
        let
          p = row(src1, w, j)
          q = row(src3, w, j)
      mm256_inserti128_si256(mm256_castsi128_si256(mm_loadu_si128(V(p))),
                             mm_loadu_si128(V(q)), 1)
  template putIn(k: int, v: M256i) =
    mm256_store_si256(addr tin[k * 32], v)
  template getOut(k: int): M256i =
    mm256_load_si256(addr tout[k * 32])
  template putOut(j: static[int], v: M256i) =
    block:
      when j < 8:
        let
          p = row(dst, outStep, j)
          q = row(dst2, outStep, j)
      else:
        let
          p = row(dst1, outStep, j)
          q = row(dst3, outStep, j)
      mm_storeu_si128(V(p), mm256_castsi256_si128(v))
      mm_storeu_si128(V(q), mm256_extracti128_si256(v, 1))

  template step(k: int, head: static[bool], t: int) =
    block:
      let
        up = mm256_permute2x128_si256(prev, mm256_loadu_si256(V(topP + uint(k))), 0x03)
        b0 = mm256_alignr_epi8(prev, up, 15)
      when Masked:
        let
          a = mm256_and_si256(prev, mA)
          b = mm256_and_si256(b0, mB)
      else:
        let
          a = prev
          b = b0
      var pred {.noinit.}: M256i
      when HasPaeth:
        when Masked:
          let c = mm256_and_si256(prevB, mC)
        else:
          let c = prevB
        let
          hi = mm256_max_epu8(a, b)
          lo = mm256_min_epu8(a, b)
          u = mm256_subs_epu8(hi, c)
          v = mm256_subs_epu8(c, lo)
          v2 = mm256_adds_epu8(v, v)
          u2 = mm256_adds_epu8(u, u)
          takeHi = mm256_cmpeq_epi8(mm256_min_epu8(v2, u), v2)
          takeLo = mm256_cmpeq_epi8(mm256_min_epu8(u2, v), u2)
        pred = mm256_blendv_epi8(mm256_blendv_epi8(c, lo, takeLo), hi, takeHi)
        prevB = b
      elif Masked:
        pred = mm256_or_si256(a, b)
      when HasAvg:
        let avg = mm256_sub_epi8(mm256_avg_epu8(a, b),
                                 mm256_and_si256(mm256_xor_si256(a, b), one))
        when HasPaeth or Masked:
          pred = mm256_blendv_epi8(pred, avg, mAvg)
        else:
          pred = avg
      var o = mm256_add_epi8(pred, mm256_load_si256(addr tin[k * 32]))
      when head:
        o = mm256_and_si256(o, mm256_loadu_si256(V(validP - uint(t + k))))
      prev = o
      mm256_store_si256(addr tout[k * 32], o)

  template runBlock(head: static[bool], t: int) =
    block:
      let
        src1 {.inject.} = src + w * 8
        src2 {.inject.} = src + w * 16
        src3 {.inject.} = src2 + w * 8
        dst1 {.inject.} = dst + outStep * 8
        dst2 {.inject.} = dst + outStep * 16
        dst3 {.inject.} = dst2 + outStep * 8
      transpose(loadRow, putIn)
      template one16(k: int) = step(k, head, t)
      each16(one16)
      transpose(getOut, putOut)
      src += Block
      dst += Block
      topP += Block

  # só os dois primeiros blocos têm x < 0
  runBlock(true, 0)
  runBlock(true, Block)
  for n in 2 ..< blocks:
    runBlock(false, 0)

# ---------------- linhas isoladas ----------------

proc addRow(src, prior, dst: uint, w: int) =
  var i = 0
  while i < w:
    mm256_storeu_si256(V(dst + uint(i)), mm256_add_epi8(
      mm256_loadu_si256(V(src + uint(i))), mm256_loadu_si256(V(prior + uint(i)))))
    i += 32

proc copyRow(src, dst: uint, w: int) =
  var i = 0
  while i < w:
    mm256_storeu_si256(V(dst + uint(i)), mm256_loadu_si256(V(src + uint(i))))
    i += 32

proc subRow(src, dst: uint, w: int) =
  ## Filtro 1: soma de prefixos.
  let last = mm256_set1_epi8(15)
  var carry = mm256_setzero_si256()
  var i = 0
  while i < w:
    var x = mm256_loadu_si256(V(src + uint(i)))
    x = mm256_add_epi8(x, mm256_slli_si256(x, 1))
    x = mm256_add_epi8(x, mm256_slli_si256(x, 2))
    x = mm256_add_epi8(x, mm256_slli_si256(x, 4))
    x = mm256_add_epi8(x, mm256_slli_si256(x, 8))
    let ends = mm256_shuffle_epi8(x, last)
    x = mm256_add_epi8(x, mm256_permute2x128_si256(ends, ends, 0x08))
    x = mm256_add_epi8(x, carry)
    mm256_storeu_si256(V(dst + uint(i)), x)
    let t = mm256_shuffle_epi8(x, last)
    carry = mm256_permute2x128_si256(t, t, 0x11)
    i += 32

proc scalarRow(filter: uint8, src, prior, dst: uint, w: int) =
  var a, c = 0
  if filter == 3:
    for x in 0 ..< w:
      let b = int(byteAt(prior + uint(x)))
      a = (int(byteAt(src + uint(x))) + ((a + b) shr 1)) and 255
      byteAt(dst + uint(x)) = uint8(a)
  else:
    for x in 0 ..< w:
      let
        b = int(byteAt(prior + uint(x)))
        pa = abs(b - c)
        pb = abs(a - c)
        pc = abs(a + b - 2 * c)
        pred = if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
      a = (int(byteAt(src + uint(x))) + pred) and 255
      c = b
      byteAt(dst + uint(x)) = uint8(a)

# ---------------- faixa ----------------

proc strip(f: ptr Frame, rows: int) =
  var
    filt {.noinit, align(32).}: array[Lanes, uint8]
    n: array[5, int]
  let w = f.w
  for i in 0 ..< Lanes:
    var t = 0'u8
    if i < rows:
      t = byteAt(f.inp + uint(i * (w + 1)))
      if t > 4: t = 0
      inc n[int(t)]
    filt[i] = t

  let
    hard = n[3] + n[4]
    blocks = (w + Lanes - 1 + Block - 1) div Block
  # custos aproximados em instruções: escalar por pixel contra frente de onda por bloco
  if hard == 0 or hard * w * 18 < blocks * 600:
    var prior = f.top
    for i in 0 ..< rows:
      let
        src = f.inp + uint(i * (w + 1)) + 1
        dst = f.outp + uint(i * f.stride)
      case filt[i]
      of 0: copyRow(src, dst, w)
      of 1: subRow(src, dst, w)
      of 2: addRow(src, prior, dst, w)
      else: scalarRow(filt[i], src, prior, dst, w)
      prior = dst
    return

  let
    v = mm256_load_si256(addr filt[0])
    is1 = mm256_cmpeq_epi8(v, mm256_set1_epi8(1))
    is2 = mm256_cmpeq_epi8(v, mm256_set1_epi8(2))
    is3 = mm256_cmpeq_epi8(v, mm256_set1_epi8(3))
    is4 = mm256_cmpeq_epi8(v, mm256_set1_epi8(4))
    both = mm256_or_si256(is3, is4)
  f.mA = mm256_or_si256(is1, both)
  f.mB = mm256_or_si256(is2, both)
  f.mC = is4
  f.mAvg = is3

  if n[3] == Lanes: wave[true, false, false](f)
  elif n[4] == Lanes: wave[false, true, false](f)
  elif n[4] == 0: wave[true, false, true](f)
  elif n[3] == 0: wave[false, true, true](f)
  else: wave[true, true, true](f)

proc runOp1*(w, h: int) =
  let
    stride = (w + 96 + 31) and not 31
    inSize = Lanes * (w + 1) + 2 * Pad
    outSize = Lanes * stride + 2 * Pad
    base = cast[uint](arena(inSize + outSize))
  var f {.noinit.}: Frame
  f.inp = base + Pad
  f.outp = base + uint(inSize + Pad)
  f.w = w
  f.stride = stride
  # a linha acima de cada faixa é a última linha de saída da faixa anterior
  f.top = f.outp + uint((Lanes - 1) * stride)
  zeroMem(V(f.top), stride)
  for i in 0 ..< 32: validTab[i] = 255
  var y = 0
  while y < h:
    let rows = min(Lanes, h - y)
    readRows(V(f.inp), w + 1, w + 1, rows)
    strip(addr f, rows)
    writeRows(V(f.outp), stride, w, rows)
    y += rows
