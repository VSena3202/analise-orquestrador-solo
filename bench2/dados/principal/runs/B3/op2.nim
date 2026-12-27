## op 2: media da janela (2r+1)^2 recortada: q = floor((2S+N)/(2N)).
##
## Linha: somas horizontais R (u16, <= 127*255) por prefixos mod 2^16 (mpsadbw).
## Anel de R com min(2r+1,h) linhas; D = Rnovo - Rvelho.
## Bordas: caminho geral (2S em i32, divisao float). 2S+N < 2^24 e exato em
## float; o quociente real dista >= 1/(2N) do proximo inteiro (> meio ulp), logo
## trunc(div_ps) e exato.
## Interior (N = (2r+1)^2 constante), estado incremental em 16 bits:
##  modo 0 (r<=7): t = S + N/2 + d;          q = t div N
##  modo 1: u = resto + d; n = D + u + j*N;  k = n div N; q += k - j
##  modo 2 (r grande): o mesmo em dois meios passos (-Rvelho, +Rnovo).
## n div N = ((n+d)*M shr 16) shr s, com s = log2(N), e = ceil(2^(16+s)/N)*N -
## 2^(16+s): d=0 e M por cima se e*nmax < 2^(16+s); senao d=1 e M por baixo, cujo
## erro N-e <= N/2 <= 2^s garante exatidao para n+1 <= 65535.
import es, arena, simd

const
  Bloco = 4          # linhas por read/write
  PFrente = 128      # bytes zerados antes de P[0] (>= 2*63)

type
  Quadro = object
    w, h, r: int
    w16, w32: int            # w arredondado para 16 e 32
    anelN, passoA: int       # linhas do anel e bytes por linha
    passoE, passoS: int      # bytes por linha de entrada/saida
    anel, p, st, cols, u, borda, ent, sai: Bytes
    lidas, noBloco, idx: int

template ld(p: Bytes, o: int): M256i = mm256_loadu_si256(p +! (o))
template gravar(p: Bytes, o: int, v: M256i) = mm256_storeu_si256(p +! (o), v)

proc proximaLinha(q: var Quadro): Bytes {.inline.} =
  if q.idx == q.noBloco:
    q.noBloco = min(Bloco, q.h - q.lidas)
    lerLinhas(q.ent +! 32, q.passoE, q.w, q.noBloco)
    q.lidas += q.noBloco
    q.idx = 0
  result = q.ent +! (q.idx * q.passoE + 32)
  inc q.idx

template w8(p: Bytes, o: int): M256i =
  # somas de 8 bytes nas posicoes o..o+15
  block:
    let x = mm256_permute4x64_epi64(ld(p, o), 0x94)
    mm256_add_epi16(mm256_mpsadbw_epu8(x, zero, 0), mm256_mpsadbw_epu8(x, zero, 0x24))

proc prefixos(lin, p: Bytes, fim: int) =
  ## P[i] = soma de lin[0..<i] mod 2^16 para i < fim (lin tem zeros nas margens).
  let zero = mm256_setzero_si256()
  var
    v = w8(lin, -16)
    acc = zero
    i = 0
  template passo(k: int) =
    let prox = w8(lin, i + k)
    acc = mm256_add_epi16(acc, mm256_add_epi16(v, mm256_permute2x128_si256(v, prox, 0x21)))
    gravar(p, 2 * (i + k), acc)
    v = prox
  while i < fim:
    passo(0)
    passo(16)
    passo(32)
    passo(48)
    i += 64

proc geral(q: ptr Quadro, x0, x1, nr: int, novo, velho, dest: Bytes, grava: bool) =
  ## Colunas [x0,x1) em passos de 16. novo/velho: linhas do anel (nil = nao ha);
  ## dest = nil: so acumula. grava: escreve Rnovo no anel.
  let
    pa = q.p +! (2 * (q.r + 1))
    pb = q.p -! (2 * q.r)
    peso = mm256_set1_epi32(cast[cint](0xFFFE0002'u32))   # (2,-2)
    fr = mm256_set1_ps(cfloat(nr))
    st = q.st
    cols = q.cols
    temNovo = not novo.isNil
    temVelho = not velho.isNil
  var x = x0
  while x < x1:
    var rn = mm256_setzero_si256()
    var rv = mm256_setzero_si256()
    if temNovo: rn = mm256_sub_epi16(ld(pa, 2 * x), ld(pb, 2 * x))
    if temVelho: rv = ld(velho, 2 * x)
    if grava and temNovo: gravar(novo, 2 * x, rn)
    let
      lo = mm256_add_epi32(ld(st, 4 * x), mm256_madd_epi16(mm256_unpacklo_epi16(rn, rv), peso))
      hi = mm256_add_epi32(ld(st, 4 * x + 32), mm256_madd_epi16(mm256_unpackhi_epi16(rn, rv), peso))
    gravar(st, 4 * x, lo)
    gravar(st, 4 * x + 32, hi)
    if not dest.isNil:
      template quoc(s: M256i, o: int): M256i =
        block:
          let nf = mm256_mul_ps(mm256_loadu_ps(cols +! (4 * x + o)), fr)
          mm256_cvttps_epi32(mm256_div_ps(
            mm256_add_ps(mm256_cvtepi32_ps(s), nf), mm256_add_ps(nf, nf)))
      let v = mm256_packs_epi32(quoc(lo, 0), quoc(hi, 32))
      mm_storeu_si128(dest +! x, mm_packus_epi16(
        mm256_castsi256_si128(v), mm256_extracti128_si256(v, 1)))
    x += 16

proc interior(q: ptr Quadro, modo: static int, anel, ant, dest: Bytes,
              mag, desl, nn, vies, jota: int) =
  ## Uma linha inteira (colunas 0..<w32) com N constante.
  let
    pa = q.p +! (2 * (q.r + 1))
    pb = q.p -! (2 * q.r)
    u = q.u
    n = q.w32
    vm = mm256_set1_epi16(cint(mag))
    vn = mm256_set1_epi16(cint(nn))
    vb = mm256_set1_epi16(cint(vies))
    vj = mm256_set1_epi8(cint(jota))
    vs = mm_cvtsi32_si128(cint(desl))
  template divN(v: M256i): M256i = mm256_srl_epi16(mm256_mulhi_epu16(v, vm), vs)
  template meio(o: int): M256i =
   block:
    let rn = mm256_sub_epi16(ld(pa, o), ld(pb, o))
    when modo == 0:
      let t = mm256_add_epi16(mm256_sub_epi16(rn, ld(anel, o)), ld(u, o))
      gravar(anel, o, rn)
      gravar(u, o, t)
      let k = divN(t)
      k
    elif modo == 1:
      let t = mm256_add_epi16(mm256_add_epi16(mm256_sub_epi16(rn, ld(anel, o)), ld(u, o)), vb)
      gravar(anel, o, rn)
      let k = divN(t)
      gravar(u, o, mm256_sub_epi16(t, mm256_mullo_epi16(k, vn)))
      k
    else:
      let a = mm256_add_epi16(mm256_sub_epi16(ld(u, o), ld(anel, o)), vb)
      gravar(anel, o, rn)
      let ka = divN(a)
      let t = mm256_add_epi16(mm256_sub_epi16(a, mm256_mullo_epi16(ka, vn)), rn)
      let kb = divN(t)
      gravar(u, o, mm256_sub_epi16(t, mm256_mullo_epi16(kb, vn)))
      mm256_add_epi16(ka, kb)
  template lote(x: int) =
    block:
      let
        k0 = meio(2 * (x))
        k1 = meio(2 * (x) + 32)
      var v = mm256_permute4x64_epi64(mm256_packus_epi16(k0, k1), 0xD8)
      when modo != 0:
        v = mm256_sub_epi8(mm256_add_epi8(v, ld(ant, x)), vj)
      gravar(dest, x, v)
  var x = 0
  while x + 64 <= n:
    lote(x)
    lote(x + 32)
    x += 64
  if x < n: lote(x)

proc paraInterior(q: ptr Quadro, x0, x1, modo, nn, c: int, linha: Bytes) =
  ## Estado i32 (2S) -> u16 do interior; `linha` tem o quociente atual.
  let
    vn = mm256_set1_epi16(cint(nn))
    vc = mm256_set1_epi16(cint(c))
    m16 = mm256_set1_epi32(0xFFFF)
  var x = x0
  while x < x1:
    let
      lo = mm256_and_si256(mm256_srli_epi32(ld(q.st, 4 * x), 1), m16)
      hi = mm256_and_si256(mm256_srli_epi32(ld(q.st, 4 * x + 32), 1), m16)
    var v = mm256_add_epi16(mm256_packus_epi32(lo, hi), vc)
    if modo != 0:
      let qq = mm256_cvtepu8_epi16(mm_loadu_si128(linha +! x))
      v = mm256_sub_epi16(v, mm256_mullo_epi16(qq, vn))
    gravar(q.u, 2 * x, v)
    x += 16

proc paraGeral(q: ptr Quadro, x0, x1, modo, nn, c: int, linha: Bytes) =
  ## Inverso de paraInterior.
  let
    vc = mm256_set1_epi16(cint(c))
    pares = mm256_set1_epi32(cint((1 shl 16) or nn))       # (N,1)
    zero = mm256_setzero_si256()
    vc32 = mm256_set1_epi32(cint(c))
  var x = x0
  while x < x1:
    var lo, hi: M256i
    if modo == 0:
      let t = ld(q.u, 2 * x)
      lo = mm256_sub_epi32(mm256_unpacklo_epi16(t, zero), vc32)
      hi = mm256_sub_epi32(mm256_unpackhi_epi16(t, zero), vc32)
    else:
      let
        v = mm256_sub_epi16(ld(q.u, 2 * x), vc)
        qq = mm256_cvtepu8_epi16(mm_loadu_si128(linha +! x))
      lo = mm256_madd_epi16(mm256_unpacklo_epi16(qq, v), pares)
      hi = mm256_madd_epi16(mm256_unpackhi_epi16(qq, v), pares)
    gravar(q.st, 4 * x, mm256_add_epi32(lo, lo))
    gravar(q.st, 4 * x + 32, mm256_add_epi32(hi, hi))
    x += 16

proc copiar(w, h: int) =
  let buf = bytes(reservar(w * 16))
  var y = 0
  while y < h:
    let k = min(16, h - y)
    if not lerExato(buf, w * k): quit(1)
    escrever(buf, w * k)
    y += k

proc suavizar*(w, h, r: int) =
  if r == 0:
    copiar(w, h)
    return
  var q = Quadro(w: w, h: h, r: r, w16: (w + 15) and not 15, w32: (w + 31) and not 31)
  let lado = 2 * r + 1
  q.anelN = min(lado, h)
  q.passoA = 2 * q.w32
  q.passoE = (32 + q.w32 + 256 + 63) and not 63
  q.passoS = q.w32
  let
    tAnel = q.anelN * q.passoA
    tP = PFrente + 2 * (q.w32 + r + 96)
    tSt = 4 * q.w32 + 64
    tU = 2 * q.w32 + 64
    tBorda = q.w32 + 64
    tEnt = Bloco * q.passoE
    tSai = Bloco * q.passoS
  let base = bytes(reservar(tAnel + tP + 2 * tSt + tU + tBorda + tEnt + tSai))
  q.anel = base
  q.p = base +! (tAnel + PFrente)
  q.st = base +! (tAnel + tP)
  q.cols = q.st +! tSt
  q.u = q.cols +! tSt
  q.borda = q.u +! tU
  q.ent = q.borda +! tBorda
  q.sai = q.ent +! tEnt
  let zero = mm256_setzero_si256()
  for o in countup(0, PFrente - 32, 32): gravar(q.p, o - PFrente, zero)
  for o in countup(0, tEnt - 32, 32): gravar(q.ent, o, zero)
  # tabela de colunas por janela (ordem dos unpack) e estado zerado
  block:
    let
      base0 = mm256_setr_epi32(0, 1, 2, 3, 8, 9, 10, 11)
      quatro = mm256_set1_epi32(4)
      vr = mm256_set1_epi32(cint(r))
      vw = mm256_set1_epi32(cint(w - 1))
      um = mm256_set1_epi32(1)
    var x = 0
    while x < q.w16:
      var c = mm256_add_epi32(base0, mm256_set1_epi32(cint(x)))
      for parte in 0 .. 1:
        let n = mm256_add_epi32(mm256_sub_epi32(
          mm256_min_epi32(mm256_add_epi32(c, vr), vw),
          mm256_max_epi32(mm256_sub_epi32(c, vr), zero)), um)
        mm256_storeu_ps(q.cols +! (4 * x + 32 * parte),
                        mm256_cvtepi32_ps(mm256_max_epi32(n, um)))
        gravar(q.st, 4 * x + 32 * parte, zero)
        c = mm256_add_epi32(c, quatro)
      x += 16

  # constantes do interior
  let
    usaInterior = w >= 2 * r + 48 and h >= 2 * r + 3
    nn = lado * lado
  var modo, mag, desl, vies, jota, c: int
  if usaInterior:
    let j = (255 * lado + nn - 1) div nn
    var nmax = 0
    if r <= 7:
      modo = 0
      nmax = 255 * nn + nn div 2
    else:
      jota = j
      vies = j * nn
      nmax = vies + 255 * lado + nn - 1
      modo = 1
      if nmax > 65534:
        modo = 2
        nmax = max(vies + nn, nn + 255 * lado)
    while (2 shl desl) <= nn: inc desl
    let pot = 1 shl (16 + desl)
    mag = (pot + nn - 1) div nn
    var delta = 0
    if (mag * nn - pot) * nmax >= pot:
      dec mag
      delta = 1
    c = nn div 2 + delta
    if modo != 0: c = nn div 2 + delta   # u = S + N/2 + d - q*N
  let
    eE = (r + 15) and not 15             # colunas [0,eE) e [eD,w16) sao borda
    eD = if usaInterior: (w - r) and not 15 else: 0
    fimP = q.w32 + r + 1
  let qp = addr q

  template linhaAnel(i: int): Bytes = q.anel +! ((i mod q.anelN) * q.passoA)

  for i in 0 ..< min(r, h):
    prefixos(q.proximaLinha(), q.p, fimP)
    geral(qp, 0, q.w16, 1, linhaAnel(i), nil, nil, true)

  var
    ns = 0                               # linhas prontas no bloco de saida
    ant: Bytes = nil
  for y in 0 ..< h:
    let
      temNovo = y + r < h
      temVelho = y - r - 1 >= 0
      dest = q.sai +! (ns * q.passoS)
    var novo, velho: Bytes = nil
    if temNovo:
      prefixos(q.proximaLinha(), q.p, fimP)
      novo = linhaAnel(y + r)
    if temVelho: velho = linhaAnel(y - r - 1)
    if usaInterior and temNovo and temVelho:
      # bordas primeiro (leem o anel antigo), sem gravar no anel
      geral(qp, 0, eE, lado, novo, velho, q.borda, false)
      geral(qp, eD, q.w16, lado, novo, velho, q.borda, false)
      case modo
      of 0: interior(qp, 0, novo, ant, dest, mag, desl, nn, vies, jota)
      of 1: interior(qp, 1, novo, ant, dest, mag, desl, nn, vies, jota)
      else: interior(qp, 2, novo, ant, dest, mag, desl, nn, vies, jota)
      var x = 0
      while x < eE:
        mm_storeu_si128(dest +! x, mm_loadu_si128(q.borda +! x))
        x += 16
      x = eD
      while x < q.w16:
        mm_storeu_si128(dest +! x, mm_loadu_si128(q.borda +! x))
        x += 16
      if y == h - 1 - r: paraGeral(qp, eE, eD, modo, nn, c, dest)
    else:
      let nr = min(h - 1, y + r) - max(0, y - r) + 1
      geral(qp, 0, q.w16, nr, novo, velho, dest, true)
      if usaInterior and y == r: paraInterior(qp, eE, eD, modo, nn, c, dest)
    ant = dest
    inc ns
    if ns == Bloco or y == h - 1:
      escreverLinhas(q.sai, q.passoS, w, ns)
      ns = 0
