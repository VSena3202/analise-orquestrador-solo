## Op 2: media da janela (2r+1)^2 recortada a imagem, empate para cima.
## Por linha de saida (nova = y+r, velha = y-r-1, linha de zeros quando fora):
##   P = prefixo modular em 16 bits de (nova - velha), guardado separado em
##   posicoes pares (Pp) e impares (Pi): P[j] = (Pp ou Pi)[j div 2];
##   D[x] = P[x+r] - P[x-r-1] (exato: |D| <= 127*255) e S[x] += D[x].
## Somas e tabelas por coluna usam, por bloco de 32 px, a ordem de `slot`.
## r <= 7 (n <= 225): S em u16 (16 x pares, 16 impares),
## q = (((S*a + b) * M) >> 16) >> 7, com a potencia de 2 tal que n*a fica em
## (128,256]; a, b, M por coluna.
## r > 7: S em i32 (8 colunas x=4j, 8 x=4j+2, 8 x=4j+1, 8 x=4j+3) e
## q = bits baixos de fma(S, rec, 2^23), rec = menor float estritamente > 1/n.
## As duas divisoes foram verificadas para todo n = cx*cy e todo S <= 255n.
import simd, bufio, arena

const
  # deslocamentos na arena (bytes)
  OffS = 0                     # somas por coluna (i32 ou u16)
  OffRec = OffS + 8448         # rec (float) ou a (u16)
  OffCx = OffRec + 8448        # cx (float) ou b (u16)
  OffM = OffCx + 8448          # M (u16)
  OffPp = OffM + 4352 + 128    # Pp[0]; 128 bytes de zeros antes, margem depois
  OffPi = OffPp + 2560         # idem para Pi
  OffZero = OffPi + 2432       # linha de zeros
  OffSai = OffZero + 2176      # linhas de saida contiguas
  TamSai = 1 shl 16
  OffAnel = OffSai + TamSai + 2112
  TamAnel = 1 shl 19           # anel de linhas de entrada

static: doAssert OffAnel + TamAnel + 64 <= TamArena

template PT(p: int): pointer = cast[pointer](p)
template ld(p: int): M256i = mm256_loadu_si256(PT(p))
template st(p: int, v: M256i) = mm256_storeu_si256(PT(p), v)

proc prefixo(nova, velha, pp, pi, W: int) =
  ## Pp[i] = P[2i] e Pi[i] = P[2i+1], para x < W arredondado a multiplo de 32.
  # pshufb: repete a ultima palavra de cada faixa
  let ultima = mm256_set1_epi16(0x0F0E'i16)
  let uns = mm256_set1_epi8(1)
  var carry = mm256_setzero_si256()
  var k = 0                                      # bytes de entrada = bytes de Pp
  template passo(d: int) =
    let n = ld(nova + k + d)
    let v = ld(velha + k + d)
    # soma dos pares (nova - velha) e prefixo dela: P nas posicoes impares
    var e = mm256_sub_epi16(mm256_maddubs_epi16(n, uns), mm256_maddubs_epi16(v, uns))
    let impar = mm256_sub_epi16(mm256_srli_epi16(n, 8), mm256_srli_epi16(v, 8))
    e = mm256_add_epi16(e, mm256_bslli_epi128(e, 2))
    e = mm256_add_epi16(e, mm256_bslli_epi128(e, 4))
    e = mm256_add_epi16(e, mm256_bslli_epi128(e, 8))
    let t = mm256_shuffle_epi8(e, ultima)
    e = mm256_add_epi16(e, mm256_permute2x128_si256(t, t, 0x08))
    e = mm256_add_epi16(e, carry)
    st(pi + k + d, e)
    st(pp + k + d, mm256_sub_epi16(e, impar))
    carry = mm256_permute4x64_epi64(mm256_shuffle_epi8(e, ultima), 0xFF)
  while k + 32 < W:
    passo(0)
    passo(32)
    k += 64
  if k < W:
    passo(0)

# Laco de saida: 64 px por volta, com 32 px de sobra se preciso. Para as colunas
# de paridade c, fr[c] + k aponta P[x+r] e tr[c] + k aponta P[x-r-1].
template varre(passoS: int, meio: untyped) =
  var fr {.noinit, inject.}: array[2, int]
  var tr {.noinit, inject.}: array[2, int]
  for c in 0 .. 1:
    let f = c + r
    let t = c - r - 1
    fr[c] = (if (f and 1) == 0: pp else: pi) + 2 * ashr(f, 1)
    tr[c] = (if (t and 1) == 0: pp else: pi) + 2 * ashr(t, 1)
  let fr0 {.inject.} = fr[0]
  let fr1 {.inject.} = fr[1]
  let tr0 {.inject.} = tr[0]
  let tr1 {.inject.} = tr[1]
  var ps {.inject.} = s
  var k {.inject.} = 0
  while k + 32 < W:
    meio(0, 0)
    meio(32, passoS)
    ps += passoS * 2
    k += 64
  if k < W:
    meio(0, 0)

proc somaLarga[saida: static bool](pp, pi, s, o, W, r: int) =
  let baixa = mm256_set1_epi32(1)                # madd: estende a palavra baixa
  let magico = mm256_set1_ps(8388608.0'f32)
  template dif(f, t: int): M256i = mm256_sub_epi16(ld(f + k), ld(t + k))
  template acumula(v: M256i, e: int): M256i =
    block:
      let soma = mm256_add_epi32(v, ld(ps + e))
      st(ps + e, soma)
      soma
  template quoc(soma: M256i, e: int): M256i =
    mm256_castps_si256(mm256_fmadd_ps(mm256_cvtepi32_ps(soma),
      mm256_loadu_ps(PT(ps + (OffRec - OffS) + e)), magico))
  template meio(d, e: int) {.dirty.} =
    block:
      let dp = mm256_sub_epi16(ld(fr0 + k + d), ld(tr0 + k + d))
      let di = mm256_sub_epi16(ld(fr1 + k + d), ld(tr1 + k + d))
      let a0 = acumula(mm256_madd_epi16(dp, baixa), e)
      let b0 = acumula(mm256_srai_epi32(dp, 16), e + 32)
      let a1 = acumula(mm256_madd_epi16(di, baixa), e + 64)
      let b1 = acumula(mm256_srai_epi32(di, 16), e + 96)
      when saida:
        # bytes 4j..4j+3 de cada dword: a0, a1, b0, b1
        let u = mm256_or_si256(quoc(a0, e), mm256_slli_epi32(quoc(a1, e + 64), 8))
        let v = mm256_or_si256(quoc(b0, e + 32), mm256_slli_epi32(quoc(b1, e + 96), 8))
        st(o + k + d, mm256_blend_epi16(u, mm256_slli_epi32(v, 16), 0xAA))
  varre(128, meio)

proc somaCurta[saida: static bool](pp, pi, s, o, W, r: int) =
  template acumula(v: M256i, e: int): M256i =
    block:
      let soma = mm256_add_epi16(v, ld(ps + e))
      st(ps + e, soma)
      soma
  template quoc(soma: M256i, e: int): M256i =
    block:
      let t = mm256_add_epi16(mm256_mullo_epi16(soma, ld(ps + (OffRec - OffS) + e)),
                              ld(ps + (OffCx - OffS) + e))
      mm256_srli_epi16(mm256_mulhi_epu16(t, ld(ps + (OffM - OffS) + e)), 7)
  template meio(d, e: int) {.dirty.} =
    block:
      let dp = mm256_sub_epi16(ld(fr0 + k + d), ld(tr0 + k + d))
      let di = mm256_sub_epi16(ld(fr1 + k + d), ld(tr1 + k + d))
      let a = acumula(dp, e)
      let b = acumula(di, e + 32)
      when saida:
        st(o + k + d, mm256_or_si256(quoc(a, e), mm256_slli_epi16(quoc(b, e + 32), 8)))
  varre(64, meio)

template contagem(i, r, tam: int): int = min(i + r, tam - 1) - max(i - r, 0) + 1

template slotLargo(x: int): int =
  (x and not 31) + 16 * (x and 1) + 8 * ((x shr 1) and 1) + ((x and 31) shr 2)

template slotCurto(x: int): int =
  (x and not 31) + 16 * (x and 1) + ((x and 31) shr 1)

proc recFaixa(rec, cx, de, ate: int, cy: float32) =
  ## rec = menor float estritamente maior que 1/(cx*cy), slots [de, ate).
  let um = mm256_set1_ps(1.0'f32)
  let vcy = mm256_set1_ps(cy)
  let zero = mm256_setzero_ps()
  var i = de
  while i < ate:
    let n = mm256_mul_ps(mm256_loadu_ps(PT(cx + 4 * i)), vcy)
    let t = mm256_div_ps(um, n)
    # residuo exato 1 - t*n >= 0 (predicado 13 = GE): sobe 1 ulp
    let m = mm256_castps_si256(mm256_cmp_ps(mm256_fnmadd_ps(t, n, um), zero, 13))
    st(rec + 4 * i, mm256_sub_epi32(mm256_castps_si256(t), m))
    i += 8

proc tabelaLarga(rec, cx, W, r, cy: int) =
  let todos = (W + 31) and not 31
  let esq = (r + 31) and not 31                  # blocos com borda esquerda
  let dir = max(W - r, 0) and not 31             # inicio dos blocos da direita
  if esq >= dir:
    recFaixa(rec, cx, 0, todos, float32(cy))
  else:
    recFaixa(rec, cx, 0, esq, float32(cy))
    recFaixa(rec, cx, dir, todos, float32(cy))
    # interior: cx = 2r+1 constante (o slot esq e interior, pois esq >= r e esq+r < W)
    # o bloco de 32 em esq e todo interior
    recFaixa(rec, cx, esq, esq + 8, float32(cy))
    let v = ld(rec + 4 * esq)
    var i = esq + 8
    while i < dir:
      st(rec + 4 * i, v)
      i += 8

proc parametros(n: int): tuple[a, b, m: uint16] =
  var a = 1
  while n * a <= 128: a *= 2
  var m = ((1 shl 23) + n * a - 1) div (n * a)
  var extra = 0
  if n == 196:                                   # unico n em que o teto falha
    m = (1 shl 23) div 196
    extra = 1
  (cast[uint16](a), uint16((n shr 1) * a + extra), uint16(m))

proc tabelaCurta(ta, tb, tm, W, r, cy: int) =
  let A = cast[ptr UncheckedArray[uint16]](ta)
  let B = cast[ptr UncheckedArray[uint16]](tb)
  let M = cast[ptr UncheckedArray[uint16]](tm)
  template coluna(x: int) =
    let q = parametros(contagem(x, r, W) * cy)
    let i = slotCurto(x)
    A[i] = q.a
    B[i] = q.b
    M[i] = q.m
  if W <= 2 * r + 32:
    for x in 0 ..< W: coluna(x)
  else:
    let q = parametros((2 * r + 1) * cy)
    let va = mm256_set1_epi16(cast[int16](q.a))
    let vb = mm256_set1_epi16(cast[int16](q.b))
    let vm = mm256_set1_epi16(cast[int16](q.m))
    var x = 0
    while x < W:
      st(ta + 2 * x, va)
      st(tb + 2 * x, vb)
      st(tm + 2 * x, vm)
      x += 16
    # a ordem por bloco de 32 exige o bloco inteiro preenchido
    if (x and 31) != 0:
      st(ta + 2 * x, va)
      st(tb + 2 * x, vb)
      st(tm + 2 * x, vm)
    for x in 0 ..< r:
      coluna(x)
      coluna(W - 1 - x)

proc copia(total: int) =
  var falta = total
  while falta > 0:
    let n = min(falta, TamAnel)
    let buf = cast[int](arena()) + OffAnel
    if not readExact(PT(buf), n): quit(0)
    writeAll(PT(buf), n)
    falta -= n

proc media[curta: static bool](W, H, r: int) =
  let base = cast[int](arena())
  let s = base + OffS
  let ta = base + OffRec
  let tb = base + OffCx
  let tm = base + OffM
  let pp = base + OffPp
  let pi = base + OffPi
  let zeros = base + OffZero
  let sai = base + OffSai
  let anel = base + OffAnel
  let N = TamAnel div W                          # linhas no anel (>= 256)
  let maxSai = TamSai div W                      # linhas no buffer de saida
  zeroMem(PT(s), 8448)
  zeroMem(PT(pp - 128), 128)
  zeroMem(PT(pi - 128), 128)
  zeroMem(PT(zeros), W + 64)
  when not curta:
    let cx = cast[ptr UncheckedArray[float32]](tb)
    for x in 0 ..< ((W + 31) and not 31):
      cx[slotLargo(x)] = float32(if x < W: contagem(x, r, W) else: 1)

  var lidas = 0

  proc garante(ate, preciso: int) {.closure.} =
    ## Garante a linha `ate` no anel, preservando as linhas >= preciso.
    while lidas <= ate:
      let pos = lidas mod N
      let k = min(min(H - lidas, N - pos), N - (lidas - preciso))
      if not readExact(PT(anel + pos * W), k * W): quit(0)
      lidas += k

  template passada(nova, velha, o: int, saida: static bool) =
    prefixo(nova, velha, pp, pi, W)
    # P[x >= W] = P[W-1]
    let ult = if ((W - 1) and 1) == 0: pp else: pi
    let fimP = mm256_set1_epi16(cast[ptr UncheckedArray[int16]](ult)[(W - 1) shr 1])
    var j = 0
    while j <= r:
      st(pp + 2 * ((W + 1) shr 1) + j, fimP)
      st(pi + 2 * (W shr 1) + j, fimP)
      j += 32
    when curta: somaCurta[saida](pp, pi, s, o, W, r)
    else: somaLarga[saida](pp, pi, s, o, W, r)

  # linhas iniciais: so acumulam
  for i in 0 ..< min(r, H):
    garante(i, 0)
    passada(anel + (i mod N) * W, zeros, 0, false)

  var cyAnt = 0
  var prontas = 0                                # linhas no buffer de saida
  for y in 0 ..< H:
    let v = y - r - 1
    let n = y + r
    if n < H: garante(n, max(v, 0))
    let cy = contagem(y, r, H)
    if cy != cyAnt:
      cyAnt = cy
      when curta: tabelaCurta(ta, tb, tm, W, r, cy)
      else: tabelaLarga(ta, tb, W, r, cy)
    let nova = if n < H: anel + (n mod N) * W else: zeros
    let velha = if v >= 0: anel + (v mod N) * W else: zeros
    passada(nova, velha, sai + prontas * W, true)
    inc prontas
    if prontas == maxSai or y == H - 1:
      writeAll(PT(sai), prontas * W)
      prontas = 0

proc op2*(W, H, r: int) =
  if r == 0: copia(W * H)
  elif r <= 7: media[true](W, H, r)
  else: media[false](W, H, r)
