## Média de caixa (2r+1)² recortada, AVX2/FMA.
## box[y] = box[y-1] + D, D = soma horizontal de (linha y+r - linha y-r-1),
## obtida por somas de prefixo mod 2^16 em layout par (Pe) / ímpar (Po).
## Cada bloco de 32 colunas guarda 16 colunas pares e depois 16 ímpares.
## r<=7: box = (s + n/2) << j em uint16, q = mulhi(box * escala, M) >> 7.
## r>7: box = s em int32, q = bits baixos de fma(s, 1/n, 2^23).
import io, simd

proc perm2x128(a, b: M256i, imm: cint): M256i {.importc: "_mm256_permute2x128_si256", header: "immintrin.h".}

const
  Margin = 64          # palavras zero antes de Pe/Po (índices negativos)
  PLen = Margin + 1024 + 96
  ChunkBytes = 32768   # linhas por bloco de E/S

template vp(a: uint): pointer = cast[pointer](a)
template load(a: uint): M256i = mm256_loadu_si256(vp(a))
template store(a: uint, v: M256i) = mm256_storeu_si256(vp(a), v)
template u16at(a: uint): ptr uint16 = cast[ptr uint16](a)
template i32at(a: uint): ptr int32 = cast[ptr int32](a)

proc copyFrame(w, h: int) =
  let rows = max(1, 2 * ChunkBytes div w)
  let buf = arena(rows * w)
  var y = 0
  while y < h:
    let k = min(rows, h - y)
    readRows(buf, w, w, k)
    writeRows(buf, w, w, k)
    y += k

proc rowPass[narrow: static bool](newP, oldP, outP, state, po, pe, maskAt: uint,
                                  nb, lag, r, j: int) {.noinline.} =
  ## Uma linha: prefixos da diferença, atualização de box e saída.
  # deslocamentos (bytes) de P para D nas colunas pares/ímpares
  template pAt(i: int): uint =
    (if (i and 1) == 0: pe else: po) + cast[uint]((i shr 1) * 2)
  let
    bsz = uint(when narrow: 192 else: 256)
    eHi = pAt(r)
    eLo = pAt(-r - 1)
    oHi = pAt(r + 1)
    oLo = pAt(-r)
    wPair = mm256_set1_epi16(cast[int16](uint16((1 shl j) * 0x0101)))
    wOdd = mm256_set1_epi16(cast[int16](uint16((1 shl j) * 0x0100)))
    lastW = mm256_set1_epi16(0x0f0e'i16)
    hiByte = mm256_set1_epi16(cast[int16](0xff00'u16))
    selLo = mm256_set1_epi32(1'i32)
    selHi = mm256_set1_epi32(0x10000'i32)
    magic = mm256_set1_ps(8388608.0'f32)
  var carry = mm256_setzero_si256()

  template prefixOf(off: uint, nvIn, ovIn: M256i) =
    block:
      let nv = nvIn
      let ov = ovIn
      let pair = mm256_sub_epi16(mm256_maddubs_epi16(nv, wPair), mm256_maddubs_epi16(ov, wPair))
      let odd = mm256_sub_epi16(mm256_maddubs_epi16(nv, wOdd), mm256_maddubs_epi16(ov, wOdd))
      var v = mm256_add_epi16(pair, mm256_slli_si256(pair, 2))
      v = mm256_add_epi16(v, mm256_slli_si256(v, 4))
      v = mm256_add_epi16(v, mm256_slli_si256(v, 8))
      let t = mm256_shuffle_epi8(v, lastW)
      v = mm256_add_epi16(v, perm2x128(t, t, 0x08))
      v = mm256_add_epi16(v, carry)
      store(po + off, v)
      store(pe + off, mm256_sub_epi16(v, odd))
      carry = mm256_broadcastw_epi16(mm_set1_epi16(cast[int16](u16at(po + off + 30)[])))
  template prefix(off: uint) =
    prefixOf(off, load(newP + off), load(oldP + off))

  template emit(off, bp: uint) =
    block:
      let dEven = mm256_sub_epi16(load(eHi + off), load(eLo + off))
      let dOdd = mm256_sub_epi16(load(oHi + off), load(oLo + off))
      when narrow:
        var xE = mm256_add_epi16(dEven, load(bp))
        var xO = mm256_add_epi16(dOdd, load(bp + 32))
        store(bp, xE)
        store(bp + 32, xO)
        xE = mm256_mullo_epi16(xE, load(bp + 64))
        xO = mm256_mullo_epi16(xO, load(bp + 96))
        let tE = mm256_mulhi_epu16(xE, load(bp + 128))
        let tOd = mm256_mulhi_epu16(xO, load(bp + 160))
        store(outP + off, mm256_blendv_epi8(mm256_srli_epi16(tE, 7), mm256_add_epi16(tOd, tOd), hiByte))
      else:
        let a0 = mm256_add_epi32(mm256_madd_epi16(dEven, selLo), load(bp))
        let a2 = mm256_add_epi32(mm256_madd_epi16(dEven, selHi), load(bp + 32))
        let a1 = mm256_add_epi32(mm256_madd_epi16(dOdd, selLo), load(bp + 64))
        let a3 = mm256_add_epi32(mm256_madd_epi16(dOdd, selHi), load(bp + 96))
        store(bp, a0)
        store(bp + 32, a2)
        store(bp + 64, a1)
        store(bp + 96, a3)
        template quo(a: M256i, k: int): M256i =
          cast[M256i](mm256_fmadd_ps(mm256_cvtepi32_ps(a), mm256_load_ps(vp(bp + 128 + uint(k * 32))), magic))
        let f0 = quo(a0, 0)
        let f2 = quo(a2, 1)
        let f1 = quo(a1, 2)
        let f3 = quo(a3, 3)
        let even = mm256_blend_epi16(f0, mm256_slli_epi32(f2, 16), 0xAA)
        let odds = mm256_blend_epi16(f1, mm256_slli_epi32(f3, 16), 0xAA)
        store(outP + off, mm256_or_si256(even, mm256_slli_epi16(odds, 8)))

  let
    last = uint((nb - 1) * 32)
    ahead = uint(lag * 32)
    stop = uint(nb * 32)
    mask = load(maskAt)
  var
    off = 0'u
    bp = state
  while off < ahead and off < last:
    prefix(off)
    off += 32
  off = 0
  template step(k: uint) =
    prefix(off + ahead + k * 32)
    emit(off + k * 32, bp + k * bsz)
  while off + ahead + 96 < last:
    step(0)
    step(1)
    step(2)
    step(3)
    off += 128
    bp += 4 * bsz
  while off + ahead < last:
    step(0)
    off += 32
    bp += bsz
  # último bloco da linha: zera os bytes depois do fim
  prefixOf(last, mm256_and_si256(load(newP + last), mask), mm256_and_si256(load(oldP + last), mask))
  # à direita da imagem P é constante (e a parte ímpar da diferença é zero)
  for i in nb ..< nb + lag:
    store(po + uint(i * 32), carry)
    store(pe + uint(i * 32), carry)
  while off < stop:
    emit(off, bp)
    off += 32
    bp += bsz

proc boxFrame[narrow: static bool](w, h, r: int) =
  let
    nb = (w + 31) div 32
    sw = nb * 32
    d = 2 * r + 1
    chunk = max(1, ChunkBytes div w)
    cap = d + 1 + chunk              # anel de linhas cruas, contíguas
    lag = (r + 31) div 32
    lo = min(nb, (r + 31) div 32)    # blocos [lo, hi): colunas completas
    hi = max(lo, min(nb, max(0, w - r) div 32))
    # estado por bloco de 32 colunas, intercalado (um só ponteiro no laço):
    # estreito: box E/O, escala E/O, multiplicador E/O; largo: box x4, 1/n x4
    bsz = when narrow: 192 else: 256
    outBytes = chunk * w + 32        # blocos transbordam na linha seguinte
    ringBytes = cap * w + 64         # o último bloco de uma linha lê além dela
    auxBytes = sw * 4                # estreito: ajuste em box; largo: colunas
    total = ringBytes + sw + outBytes + nb * bsz + auxBytes + 2 * PLen * 2 + 256
    mem = cast[uint](arena(total))
    ring = mem
    zrow = ring + uint(ringBytes)
    outBuf = zrow + uint(sw)
    state = (outBuf + uint(outBytes) + 63) and not 63'u
    aux = state + uint(nb * bsz)
    peBase = aux + uint(auxBytes)
    poBase = peBase + uint(PLen * 2)
    pe = peBase + uint(Margin * 2)
    po = poBase + uint(Margin * 2)

  # zeros permanentes: linha ausente, margens de P e ajuste aplicado a box
  for i in countup(0, sw - 32, 32): store(zrow + uint(i), mm256_setzero_si256())
  for i in countup(0, Margin * 2 - 32, 32):
    store(peBase + uint(i), mm256_setzero_si256())
    store(poBase + uint(i), mm256_setzero_si256())
  when narrow:
    for i in countup(0, sw * 2 - 32, 32): store(aux + uint(i), mm256_setzero_si256())

  template countX(x: int): int = max(1, min(x + r, w - 1) - max(x - r, 0) + 1)
  template lane(x: int): int =   # posição da coluna x dentro do seu bloco
    when narrow: (x and 1) * 16 + (x and 31) shr 1
    else: (x and 1) * 16 + ((x shr 1) and 1) * 8 + (x and 31) shr 2
  template boxAt(x: int): uint =
    state + uint((x shr 5) * bsz + lane(x) * (when narrow: 2 else: 4))

  var j = 0   # escala global (narrow)
  when narrow:
    while (d * d) shl (j + 1) <= 256: inc j

  var nread = 0
  template ensure(row: int) =
    while nread <= row and nread < h:
      let slot = nread mod cap
      let k = min(min(chunk, h - nread), cap - slot)
      readRows(vp(ring + uint(slot * w)), w, w, k)
      nread += k
  template rowPtr(y: int): uint = ring + uint((y mod cap) * w)

  # box inicial = somas da janela da linha -1 (linhas 0..r-1)
  block:
    var tmp {.noinit.}: array[2048, uint16]
    let t = cast[uint](addr tmp[0])
    for i in countup(0, sw * 2 - 32, 32): store(t + uint(i), mm256_setzero_si256())
    for y in 0 ..< min(r, h):
      ensure(y)
      let p = rowPtr(y)
      for i in countup(0, sw - 16, 16):
        let a = t + uint(i * 2)
        store(a, mm256_add_epi16(load(a), mm256_cvtepu8_epi16(mm_loadu_si128(vp(p + uint(i))))))
    var s = 0
    for x in 0 ..< min(r, w): s += int(tmp[x])
    for x in 0 ..< sw:
      if x + r < w: s += int(tmp[x + r])
      if x - r - 1 >= 0 and x - r - 1 < w: s -= int(tmp[x - r - 1])
      when narrow:
        u16at(boxAt(x))[] = cast[uint16](s shl j)
      else:
        i32at(boxAt(x))[] = int32(s)

  when not narrow:
    for x in 0 ..< sw:
      i32at(aux + uint(((x and not 31) + lane(x)) * 4))[] = int32(countX(x))

  var maskBytes {.noinit.}: array[64, uint8]
  for i in 0 ..< 64: maskBytes[i] = if i < 32: 255'u8 else: 0'u8
  let maskAt = cast[uint](addr maskBytes[sw - w])

  # tabelas por coluna para a contagem vertical ny
  template tables(ny: int) =
    when narrow:
      block:
        template params(cx: int, a, s, m: untyped) =
          let n = cx * ny
          var jn = j
          while n shl (jn + 1) <= 256: inc jn
          # n=196: o recíproco por excesso erra em s altos; usa o por falta e x+1
          let fix = int(n == 196)
          let a = cast[uint16]((n div 2 + fix) shl j)
          let s = uint16(1 shl (jn - j))
          let den = n shl jn
          let m = uint16(((1 shl 23) + den - 1) div den - fix)
        params(d, a, s, m)
        let
          va = mm256_set1_epi16(cast[int16](a))
          vs = mm256_set1_epi16(cast[int16](s))
          vm = mm256_set1_epi16(cast[int16](m))
        for b in 0 ..< nb:
          let o = state + uint(b * bsz)
          store(o + 64, vs)
          store(o + 96, vs)
          store(o + 128, vm)
          store(o + 160, vm)
          store(aux + uint(b * 64), va)
          store(aux + uint(b * 64 + 32), va)
        template patch(x: int) =
          let cx = countX(x)
          if cx != d:
            params(cx, ax, sx, mx)
            let o = boxAt(x)
            u16at(o + 64)[] = sx
            u16at(o + 128)[] = mx
            u16at(aux + uint(((x and not 31) + lane(x)) * 2))[] = ax
        let left = min(r, sw)
        for x in 0 ..< left: patch(x)
        for x in max(left, w - r) ..< sw: patch(x)
    else:
      block:
        let vy = mm256_set1_epi32(int32(ny))
        let one = mm256_set1_epi32(1'i32)
        let onef = mm256_set1_ps(1.0'f32)
        template recip(cnt: M256i): M256 =
          block:
            let n = mm256_mullo_epi32(cnt, vy)
            let q = mm256_div_ps(onef, mm256_cvtepi32_ps(n))
            # n par: 1 ulp acima, para que empates subam
            var res {.noinit.}: M256
            res = cast[M256](mm256_add_epi32(cast[M256i](q), mm256_andnot_si256(n, one)))
            res
        let vr = cast[M256i](recip(mm256_set1_epi32(int32(d))))
        for b in 0 ..< nb:
          let o = state + uint(b * bsz + 128)
          if b >= lo and b < hi:
            for k in 0 ..< 4: store(o + uint(k * 32), vr)
          else:
            for k in 0 ..< 4:
              mm256_store_ps(vp(o + uint(k * 32)), recip(load(aux + uint(b * 128 + k * 32))))

  # o arredondamento (n/2) fica embutido em box no caminho estreito
  template adjust(op: untyped) =
    when narrow:
      for b in 0 ..< nb:
        for k in 0 ..< 2:
          let o = state + uint(b * bsz + k * 32)
          store(o, op(load(o), load(aux + uint(b * 64 + k * 32))))

  var lastNy = -1
  var outRows = 0
  for y in 0 ..< h:
    ensure(y + r)
    let newP = if y + r < h: rowPtr(y + r) else: zrow
    let oldP = if y - r - 1 >= 0: rowPtr(y - r - 1) else: zrow
    let ny = min(y + r, h - 1) - max(y - r, 0) + 1
    if ny != lastNy:
      adjust(mm256_sub_epi16)
      tables(ny)
      adjust(mm256_add_epi16)
      lastNy = ny
    rowPass[narrow](newP, oldP, outBuf + uint(outRows * w), state, po, pe, maskAt,
                    nb, lag, r, j)
    inc outRows
    if outRows == chunk or y == h - 1:
      writeRows(vp(outBuf), w, w, outRows)
      outRows = 0

proc runOp2*(w, h, r: int) =
  if r == 0: copyFrame(w, h)
  elif r <= 7: boxFrame[true](w, h, r)
  else: boxFrame[false](w, h, r)
