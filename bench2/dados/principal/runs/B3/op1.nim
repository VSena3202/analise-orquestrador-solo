## op 1: reconstrucao dos filtros PNG em frente de onda (AVX2).
##
## Linhas "limpas" (0, 1, e 2 apos limpa) sao decodificadas no espaco de linhas.
## As demais viram "lanes" de uma onda de 32 linhas processada em diagonais:
## no passo t a lane i trata x = t-i, e o B da lane i e a lane i-1.
## Entradas e saidas ficam em aneis de Anel linhas, lidos em blocos de Bloco.
import es, arena, simd

const
  Bloco = 32            # linhas por read
  Anel = 3 * Bloco      # linhas residentes
  Folga = 96            # passo da saida = w+Folga: lixo vai ate x em [-31, w+62]
  Margem = 160          # bytes mapeados antes/depois de cada area

  # tipos de onda
  SoPaeth = 0           # todas as lanes filtro 4
  SoMedia = 1           # todas filtro 3
  Mascarada = 2         # 4 junto de 2/1/0/crua
  Mista = 3             # ha 3 e outras

type
  Lanes = object
    n: int                              # lanes ocupadas
    tem3, tem4, temOutra: bool
    idx: array[32, int32]               # fonte da lane i - i, relativa a base
    dst: array[32, Bytes]               # destino da lane i - i
    mA, mB, mC, m3: array[32, uint8]    # mascaras por lane
    topo: Bytes                         # linha acima da lane 0
    primeira, ultima: int               # linhas das lanes extremas

var ativo: array[64, uint8]             # 32 x FF, 32 x 00

template carrega(p: untyped): M256i = mm256_loadu_si256(cast[pointer](p))
template grava(p, v: untyped) = mm256_storeu_si256(cast[pointer](p), v)

# ---------------- linhas limpas ----------------

proc somaPrefixo(ent, sai: Bytes, w: int) {.noinline.} =
  ## filtro 1: soma de prefixos de bytes, 32 por vez.
  let
    quinze = mm256_set1_epi8(15)
  var
    transporte = mm256_setzero_si256()
    x = 0
  template passo(d: int) =
    var v = carrega(ent +! (x + d))
    v = mm256_add_epi8(v, mm256_slli_si256(v, 1))
    v = mm256_add_epi8(v, mm256_slli_si256(v, 2))
    v = mm256_add_epi8(v, mm256_slli_si256(v, 4))
    v = mm256_add_epi8(v, mm256_slli_si256(v, 8))
    # total da lane baixa entra na alta
    v = mm256_add_epi8(v, mm256_shuffle_epi8(
          mm256_permute2x128_si256(v, v, 0x08), quinze))
    v = mm256_add_epi8(v, transporte)
    grava(sai +! (x + d), v)
    transporte = mm256_shuffle_epi8(mm256_permute2x128_si256(v, v, 0x11), quinze)
  while x < w:
    passo(0)
    passo(32)
    x += 64

proc somaTopo(ent, topo, sai: Bytes, w: int) {.noinline.} =
  ## filtro 2.
  var x = 0
  while x < w:
    grava(sai +! x, mm256_add_epi8(carrega(ent +! x), carrega(topo +! x)))
    grava(sai +! (x + 32),
          mm256_add_epi8(carrega(ent +! (x + 32)), carrega(topo +! (x + 32))))
    x += 64

# ---------------- onda ----------------

proc onda(tipo: static int, L: var Lanes, base: Bytes, blocos: int) {.noinline.} =
  var
    quadro {.noinit.}: array[32, M256i]   # 8 passos-de-4 x 4 grupos de lanes
    v = mm256_setzero_si256()             # pixels do passo anterior (= A)
    c = mm256_setzero_si256()             # B do passo anterior
  let
    zero = mm256_setzero_si256()
    um = mm256_set1_epi8(1)
    mA = carrega(addr L.mA[0])
    mB = carrega(addr L.mB[0])
    mC = carrega(addr L.mC[0])
    m3 = carrega(addr L.m3[0])
    junta = mm256_setr_epi8(0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15,
                            0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15)
  # grupo g: lanes 4g..4g+3 (metade baixa) e 16+4g..19+4g (alta)
  template indices(g: int): M256i =
    mm256_set_m128i(mm_loadu_si128(addr L.idx[16 + 4*g]),
                    mm_loadu_si128(addr L.idx[4*g]))
  let
    i0 = indices(0)
    i1 = indices(1)
    i2 = indices(2)
    i3 = indices(3)
  var
    fonte = base
    topo = L.topo -! 15
    t0 = 0

  template passo(d: M256i, t: int, inicio: static bool) =
    # B = (topo[x], v[0..30]); o load do topo e operando de memoria
    let b = mm256_alignr_epi8(v,
              mm256_permute2x128_si256(v, carrega(topo +! t), 0x02), 15)
    var p {.noinit.}: M256i
    when tipo != SoMedia:
      var a1 {.noinit.}, b1 {.noinit.}, c1 {.noinit.}: M256i
      when tipo == SoPaeth:
        a1 = v
        b1 = b
        c1 = c
      else:
        a1 = mm256_and_si256(v, mA)
        b1 = mm256_and_si256(b, mB)
        c1 = mm256_and_si256(c, mC)
      # Paeth em 8 bits: u = hi-c, s = c-lo (saturados);
      # hi se u >= 2s, lo se s >= 2u, senao c (empates equivalentes)
      let
        lo = mm256_min_epu8(a1, b1)
        hi = mm256_max_epu8(a1, b1)
        u = mm256_subs_epu8(hi, c1)
        s = mm256_subs_epu8(c1, lo)
        ehHi = mm256_cmpeq_epi8(mm256_subs_epu8(s, mm256_subs_epu8(u, s)), zero)
        ehLo = mm256_cmpeq_epi8(mm256_subs_epu8(u, mm256_subs_epu8(s, u)), zero)
      p = mm256_blendv_epi8(mm256_blendv_epi8(c1, hi, ehHi), lo, ehLo)
    when tipo == SoMedia or tipo == Mista:
      # (a+b) div 2
      let media = mm256_sub_epi8(mm256_avg_epu8(v, b),
                    mm256_and_si256(mm256_xor_si256(v, b), um))
      when tipo == SoMedia: p = media
      else: p = mm256_blendv_epi8(p, media, m3)
    v = mm256_add_epi8(d, p)
    when inicio:
      # lanes ainda em x < 0 valem 0
      v = mm256_and_si256(v, carrega(addr ativo[31 - (t)]))
    c = b

  template quatro(k: int, inicio: static bool) =
    block:
      # transposicao de entrada: 4 colunas de 32 linhas -> 4 diagonais
      let
        g0 = mm256_shuffle_epi8(mm256_i32gather_epi32(fonte +! (4*k), i0, 1), junta)
        g1 = mm256_shuffle_epi8(mm256_i32gather_epi32(fonte +! (4*k), i1, 1), junta)
        g2 = mm256_shuffle_epi8(mm256_i32gather_epi32(fonte +! (4*k), i2, 1), junta)
        g3 = mm256_shuffle_epi8(mm256_i32gather_epi32(fonte +! (4*k), i3, 1), junta)
        e = mm256_unpacklo_epi32(g0, g1)
        f = mm256_unpacklo_epi32(g2, g3)
        g = mm256_unpackhi_epi32(g0, g1)
        h = mm256_unpackhi_epi32(g2, g3)
        d0 = mm256_unpacklo_epi64(e, f)
        d1 = mm256_unpackhi_epi64(e, f)
        d2 = mm256_unpacklo_epi64(g, h)
        d3 = mm256_unpackhi_epi64(g, h)
      passo(d0, 4*k, inicio)
      let r0 = v
      passo(d1, 4*k + 1, inicio)
      let r1 = v
      passo(d2, 4*k + 2, inicio)
      let r2 = v
      passo(d3, 4*k + 3, inicio)
      # 1a metade da transposicao de saida: um dword de 4 pixels por lane
      let
        x0 = mm256_unpacklo_epi8(r0, r1)
        x1 = mm256_unpackhi_epi8(r0, r1)
        x2 = mm256_unpacklo_epi8(r2, v)
        x3 = mm256_unpackhi_epi8(r2, v)
      quadro[k] = mm256_unpacklo_epi16(x0, x2)
      quadro[8 + k] = mm256_unpackhi_epi16(x0, x2)
      quadro[16 + k] = mm256_unpacklo_epi16(x1, x3)
      quadro[24 + k] = mm256_unpackhi_epi16(x1, x3)

  template saida(g: int) =
    # 2a metade: 8 dwords de cada lane -> 32 bytes contiguos da linha
    block:
      let
        p = mm256_unpacklo_epi32(quadro[8*g + 0], quadro[8*g + 1])
        q = mm256_unpackhi_epi32(quadro[8*g + 0], quadro[8*g + 1])
        r = mm256_unpacklo_epi32(quadro[8*g + 2], quadro[8*g + 3])
        s = mm256_unpackhi_epi32(quadro[8*g + 2], quadro[8*g + 3])
        p4 = mm256_unpacklo_epi32(quadro[8*g + 4], quadro[8*g + 5])
        q4 = mm256_unpackhi_epi32(quadro[8*g + 4], quadro[8*g + 5])
        r4 = mm256_unpacklo_epi32(quadro[8*g + 6], quadro[8*g + 7])
        s4 = mm256_unpackhi_epi32(quadro[8*g + 6], quadro[8*g + 7])
      template par(j: int, a, outro: M256i) =
        block:
          let
            y = a
            z = outro
          grava(L.dst[4*g + j] +! t0, mm256_permute2x128_si256(y, z, 0x20))
          grava(L.dst[16 + 4*g + j] +! t0, mm256_permute2x128_si256(y, z, 0x31))
      par(0, mm256_unpacklo_epi64(p, r), mm256_unpacklo_epi64(p4, r4))
      par(1, mm256_unpackhi_epi64(p, r), mm256_unpackhi_epi64(p4, r4))
      par(2, mm256_unpacklo_epi64(q, s), mm256_unpacklo_epi64(q4, s4))
      par(3, mm256_unpackhi_epi64(q, s), mm256_unpackhi_epi64(q4, s4))

  template trinta_e_dois(inicio: static bool) =
    quatro(0, inicio)
    quatro(1, inicio)
    quatro(2, inicio)
    quatro(3, inicio)
    quatro(4, inicio)
    quatro(5, inicio)
    quatro(6, inicio)
    quatro(7, inicio)
    saida(0)
    saida(1)
    saida(2)
    saida(3)
    fonte = fonte +! 32
    topo = topo +! 32
    t0 += 32

  trinta_e_dois(true)
  for _ in 1 ..< blocos:
    trinta_e_dois(false)

# ---------------- quadro ----------------

proc reconstruir*(w, h: int) =
  let
    le = w + 1                    # linha de entrada
    ls = w + Folga                # linha de saida
    nAnel = min(h, Anel)
    tEnt = nAnel * le
    tSai = nAnel * ls
    tAux = w + Margem             # linha de zeros e linha de descarte
    base = bytes(reservar(Margem + tEnt + Margem + tSai + Margem + 2 * tAux))
    ent = base +! Margem
    sai = ent +! (tEnt + Margem)
    zeros = sai +! (tSai + Margem)
    lixo = zeros +! tAux
    blocos = (w + 31 + 31) div 32
  zeroMem(zeros, tAux)            # a arena pode ter residuos
  for i in 0 ..< 32: ativo[i] = 255

  var
    L {.noinit.}: Lanes
    onde: array[Anel, pointer]    # onde ficou a linha pronta (filtro 0: na entrada)
    adiadas: array[Anel, int]     # filtro 2 sujas fora de onda
    nAdiadas = 0
    lidas, feitas, escritas = 0
    suja = false                  # a linha anterior e suja

  template entrada(y: int): Bytes = ent +! ((y mod Anel) * le + 1)
  template destino(y: int): Bytes = sai +! ((y mod Anel) * ls)
  template pronta(y: int): Bytes =
    (if y < 0: zeros else: bytes(onde[y mod Anel]))
  template filtro(y: int): uint8 = ent[(y mod Anel) * le]

  proc limpa() =
    L.n = 0
    L.tem3 = false
    L.tem4 = false
    L.temOutra = false
  limpa()

  template direta(y: int) =
    block:
      let
        yy = y
        s = entrada(yy)
        d = destino(yy)
      case filtro(yy)
      of 0: onde[yy mod Anel] = s         # sem copia
      of 1:
        somaPrefixo(s, d, w)
        onde[yy mod Anel] = d
      else:
        somaTopo(s, pronta(yy - 1), d, w)
        onde[yy mod Anel] = d

  proc roda() =
    if L.n > 0:
      for i in L.n ..< 32:        # lanes vazias
        L.idx[i] = int32((cast[int](zeros) -% cast[int](base)) - i)
        L.dst[i] = lixo -! i
        L.mA[i] = 0
        L.mB[i] = 0
        L.mC[i] = 0
        L.m3[i] = 0
      if not L.temOutra and not L.tem3: onda(SoPaeth, L, base, blocos)
      elif not L.temOutra and not L.tem4: onda(SoMedia, L, base, blocos)
      elif not L.tem3: onda(Mascarada, L, base, blocos)
      else: onda(Mista, L, base, blocos)
      limpa()
    for k in 0 ..< nAdiadas:
      direta(adiadas[k])
    nAdiadas = 0

  proc poe(y: int, f: int, fonte: Bytes) =
    ## f = filtro da lane; -1 = crua (fonte ja decodificada).
    let
      i = L.n
      d = destino(y)
    if i == 0:
      L.topo = pronta(y - 1)
      L.primeira = y
    L.idx[i] = int32((cast[int](fonte) -% cast[int](base)) - i)
    L.dst[i] = d -! i
    L.mA[i] = (if f == 4 or f == 1: 255'u8 else: 0'u8)
    L.mB[i] = (if f == 4 or f == 2: 255'u8 else: 0'u8)
    L.mC[i] = (if f == 4: 255'u8 else: 0'u8)
    L.m3[i] = (if f == 3: 255'u8 else: 0'u8)
    if f == 3: L.tem3 = true
    elif f == 4: L.tem4 = true
    else: L.temOutra = true
    onde[y mod Anel] = d
    L.ultima = y
    L.n = i + 1
    if L.n == 32: roda()

  var pendente = -1               # linha 0/1 reservada para preceder uma 3/4

  while feitas < h:
    # libera as posicoes do anel que o proximo bloco vai ocupar
    let n = min(Bloco, h - lidas)
    let limite = lidas + n - Anel   # linhas < limite serao sobrescritas
    if (L.n > 0 and L.primeira <= limite) or
       (nAdiadas > 0 and adiadas[0] <= limite):
      roda()
    var prontas = feitas
    if L.n > 0: prontas = min(prontas, L.primeira)
    if nAdiadas > 0: prontas = min(prontas, adiadas[0])
    while escritas < prontas:
      let
        p = escritas mod Anel
        k = min(prontas - escritas, Anel - p)
      escreverPonteiros(cast[ptr UncheckedArray[pointer]](addr onde[p]), w, k)
      escritas += k
    # um bloco e contiguo no anel (Anel multiplo de Bloco)
    if not lerExato(ent +! ((lidas mod Anel) * le), n * le): quit(1)
    for y in lidas ..< lidas + n:
      if filtro(y) > 4'u8: quit(1)
    lidas += n

    while feitas < lidas:
      let
        y = feitas
        f = int(filtro(y))
      if f >= 3:
        if y > 0 and not (L.n > 0 and L.ultima == y - 1):
          # antecessora limpa (ou ja pronta): na lane 0 basta a memoria
          if pendente == y - 1:
            if L.n == 0: direta(y - 1)
            else: poe(y - 1, int(filtro(y - 1)), entrada(y - 1))
            pendente = -1
          elif L.n > 0:
            poe(y - 1, -1, pronta(y - 1))
        poe(y, f, entrada(y))
        suja = true
      elif f == 2 and suja:
        var z = y + 1
        while z < lidas and filtro(z) == 2'u8: inc z
        let precisa = if z < lidas: filtro(z) >= 3'u8 else: lidas < h
        if precisa:
          poe(y, 2, entrada(y))
        elif L.n == 0:
          direta(y)
        else:
          adiadas[nAdiadas] = y
          inc nAdiadas
      else:
        suja = false
        if f != 2 and y + 1 < lidas and filtro(y + 1) >= 3'u8:
          pendente = y
        else:
          direta(y)
      inc feitas

  roda()
  while escritas < h:
    let
      p = escritas mod Anel
      k = min(h - escritas, Anel - p)
    escreverPonteiros(cast[ptr UncheckedArray[pointer]](addr onde[p]), w, k)
    escritas += k
