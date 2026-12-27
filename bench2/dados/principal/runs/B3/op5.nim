## op 5: distancia Manhattan ao zero mais proximo, saturada em 255.
## L1 separavel; anel de 9 pedacos de 32 linhas (8 de antecipacao, so fontes
## ate 254 linhas abaixo importam). Por pedaco, conforme a densidade:
##  - denso: distancia vertical g por coluna e, por linha, passos de cone
##    f(x) = min(f(x), min(f(x-s), f(x+s)) + s), s = 1,3,9,27,81,133;
##  - esparso: mapa de bits das fontes, duas passadas verticais e, por fonte,
##    uma rampa |x-x'| (o resto da linha ja e 1-Lipschitz).
## A linha anterior ja pronta (carry) serve de fonte vertical nos dois casos.
import es, arena, simd

const
  B = 32          # linhas por pedaco
  NS = 9          # pedacos no anel
  LinF = 2112     # bytes por linha auxiliar de colunas
  Marg = 256      # margem das linhas auxiliares (>= maior passo)
  LinT = 2048 + 2 * Marg + 64
  DensoInv = 96   # denso se mais de 1 zero a cada DensoInv pixels

proc ctz(x: uint64): cint {.importc: "__builtin_ctzll", nodecl.}
proc popc(x: uint32): cint {.importc: "__builtin_popcount", nodecl.}

template V(p: Bytes, o: int): M256i = mm256_loadu_si256(p +! o)
template S(p: Bytes, o: int, v: M256i) = mm256_storeu_si256(p +! o, v)
template um(): M256i = mm256_set1_epi8(1)
template cheio(): M256i = mm256_set1_epi8(-1)
template mins(a, b: M256i): M256i = mm256_min_epu8(a, b)
template soma(a, b: M256i): M256i = mm256_adds_epu8(a, b)
template fontes(p: Bytes, o: int): M256i =
  mm256_cmpeq_epi8(V(p, o), mm256_setzero_si256())

template porVetor(ww: int, j, corpo: untyped) =
  ## j = 0,32,.. e o ultimo em ww-32 (sobreposto). Corpo deve ser idempotente.
  block:
    var j = 0
    let fim = ww - 32
    while j < fim:
      block: corpo
      j += 32
    j = fim
    block: corpo

template porVetor4(ww: int, j, corpo: untyped) =
  ## Igual, desenrolado 4x.
  block:
    var j = 0
    let fim = ww - 32
    while j + 96 < fim:
      block: corpo
      j += 32
      block: corpo
      j += 32
      block: corpo
      j += 32
      block: corpo
      j += 32
    while j < fim:
      block: corpo
      j += 32
    j = fim
    corpo

proc preencher(p: Bytes, n: int, v: cint) =
  ## n >= 32
  let c = mm256_set1_epi8(v)
  porVetor(n, j): S(p, j, c)

proc copiar(d, s: Bytes, n: int) =
  porVetor(n, j): S(d, j, V(s, j))

# ---------------------------------------------------------------- horizontal

proc passo(a: Bytes, ww: int, s: static int) {.inline.} =
  ## passo de cone no proprio buffer (valores ja atualizados so ajudam)
  let k = mm256_set1_epi8(cint(s))
  porVetor4(ww, j):
    S(a, j, mins(soma(mins(V(a, j - s), V(a, j + s)), k), V(a, j)))

proc passoFim(d, a: Bytes, ww: int, s: static int): M256i {.inline, noinit.} =
  ## ultimo passo: grava na saida e devolve o maximo (por coluna de vetor)
  let k = mm256_set1_epi8(cint(s))
  var m = mm256_setzero_si256()
  porVetor4(ww, j):
    let v = mins(soma(mins(V(a, j - s), V(a, j + s)), k), V(a, j))
    S(d, j, v)
    m = mm256_max_epu8(m, v)
  m

proc primeiro(d, g, ant: Bytes, ww: int): M256i {.inline, noinit.} =
  ## d = min(g, ant+1, g(x-1)+1, g(x+1)+1); g precisa de 255 em -1 e ww
  var m = mm256_setzero_si256()
  porVetor4(ww, j):
    let v = mins(soma(mins(mins(V(g, j - 1), V(g, j + 1)), V(ant, j)), um()),
                 V(g, j))
    S(d, j, v)
    m = mm256_max_epu8(m, v)
  m

template ate(m: M256i, c: int): bool =
  ## todos os bytes de m <= c
  block:
    let t = mm256_subs_epu8(m, mm256_set1_epi8(cint(c)))
    mm256_testz_si256(t, t) != 0

proc passos(m: M256i): int {.inline.} =
  ## passos necessarios se a linha anterior tem maximo m
  ## (coberturas acumuladas 1,4,13,40,121,254)
  if ate(m, 13):
    if ate(m, 1): 1
    elif ate(m, 4): 2
    else: 3
  elif ate(m, 40): 4
  elif ate(m, 121): 5
  else: 6

proc linhaDensa(p, ant, a: Bytes, ww, n: int): M256i {.inline, noinit.} =
  ## p: linha g, vira a linha final. n = numero de passos.
  let
    e = p[-1]
    d = p[ww]
  p[-1] = 255
  p[ww] = 255
  if n == 1:
    result = primeiro(p, p, ant, ww)
    p[ww] = d
    p[-1] = e
  else:
    discard primeiro(a, p, ant, ww)
    p[ww] = d
    p[-1] = e
    if n == 2: result = passoFim(p, a, ww, 3)
    else:
      passo(a, ww, 3)
      if n == 3: result = passoFim(p, a, ww, 9)
      else:
        passo(a, ww, 9)
        if n == 4: result = passoFim(p, a, ww, 27)
        else:
          passo(a, ww, 27)
          if n == 5: result = passoFim(p, a, ww, 81)
          else:
            passo(a, ww, 81)
            result = passoFim(p, a, ww, 133)

# ---------------------------------------------------------------- vertical

template tiras(ww: int, nv: static int, j, corpo: untyped) =
  ## tiras de nv vetores; a ultima sobreposta
  block:
    var j = 0
    let fim = ww - 32 * nv
    while j < fim:
      corpo
      j += 32 * nv
    j = fim
    corpo

proc verticalT(ped, carry, e: Bytes, ww, n: int, nv: static int) =
  ## no lugar: cru -> g. carry = linha de cima; e = fontes abaixo do pedaco.
  tiras(ww, nv, j):
    var u {.noinit.}: array[nv, M256i]
    for i in 0 ..< nv: u[i] = V(carry, j + 32 * i)
    var p = ped +! j
    for y in 0 ..< n:
      for i in 0 ..< nv:
        u[i] = mm256_andnot_si256(fontes(p, 32 * i), soma(u[i], um()))
        S(p, 32 * i, u[i])
      p = p +! ww
    for i in 0 ..< nv: u[i] = V(e, j + 32 * i)
    for y in 0 ..< n:
      p = p -! ww
      for i in 0 ..< nv:
        u[i] = mins(soma(u[i], um()), V(p, 32 * i))
        S(p, 32 * i, u[i])

proc primeiraFonteT(f, ped: Bytes, ww, n: int, nv: static int) =
  ## f[x] = linha da primeira fonte da coluna no pedaco (255 se nao ha)
  tiras(ww, nv, j):
    var u {.noinit.}: array[nv, M256i]
    for i in 0 ..< nv: u[i] = cheio()
    var p = ped +! (j + n * ww)
    for y in 0 ..< n:
      p = p -! ww
      for i in 0 ..< nv:
        u[i] = mm256_andnot_si256(fontes(p, 32 * i), soma(u[i], um()))
    for i in 0 ..< nv: S(f, j + 32 * i, u[i])

proc denso(ped, carry, e, a: Bytes, ww, n: int) =
  if ww >= 128: verticalT(ped, carry, e, ww, n, 4)
  else: verticalT(ped, carry, e, ww, n, 1)
  var m = mm256_setzero_si256()
  porVetor(ww, j): m = mm256_max_epu8(m, V(carry, j))
  var
    ant = carry
    p = ped
  for y in 0 ..< n:
    m = linhaDensa(p, ant, a, ww, passos(m))
    ant = p
    p = p +! ww

# ---------------------------------------------------------------- esparso

type Mapa = ptr UncheckedArray[uint64]

proc rampas(l: Bytes, bm: Mapa, nw, ww: int, r0, r1: M256i) {.inline.} =
  ## l = min(l, |x - x'|) para cada fonte x' da linha; l e 1-Lipschitz, logo
  ## para de estender quando a rampa ja nao melhora a borda.
  for i in 0 ..< nw:
    var bits = bm[i]
    while bits != 0:
      let
        x = i * 64 + int(ctz(bits))
        q = l +! x
      bits = bits and (bits - 1)
      S(q, -32, mins(V(q, -32), r0))
      S(q, 0, mins(V(q, 0), r1))
      var k = 33
      while x >= k and int(l[x - k]) > k:
        S(q, -k - 31, mins(V(q, -k - 31), soma(r0, mm256_set1_epi8(cint(k - 1)))))
        k += 32
      k = 32
      while x + k < ww and int(l[x + k]) > k:
        S(q, k, mins(V(q, k), soma(r1, mm256_set1_epi8(cint(k)))))
        k += 32

proc esparso(ped, carry, e, a, pl, bl: Bytes, bm: Mapa, nw, ww, n: int) =
  var tab {.noinit.}: array[64, uint8]
  for i in 0 ..< 32:
    tab[i] = uint8(32 - i)
    tab[32 + i] = uint8(i)
  let
    r0 = V(bytes(addr tab), 0)
    r1 = V(bytes(addr tab), 32)
    fim = ww - 32
  # de cima para baixo
  porVetor(ww, j): S(pl, j, soma(V(carry, j), um()))
  var p = ped
  for y in 0 ..< n:
    rampas(pl, cast[Mapa](addr bm[y * nw]), nw, ww, r0, r1)
    let cauda = V(pl, fim)
    var j = 0
    while j < fim:
      let v = V(pl, j)
      S(p, j, v)
      S(pl, j, soma(v, um()))
      j += 32
    S(p, fim, cauda)
    S(pl, fim, soma(cauda, um()))
    p = p +! ww
  # fontes abaixo do pedaco: relaxacao horizontal completa, uma vez
  copiar(a, e, ww)
  passo(a, ww, 1)
  passo(a, ww, 3)
  passo(a, ww, 9)
  passo(a, ww, 27)
  passo(a, ww, 81)
  passo(a, ww, 133)
  porVetor(ww, j): S(bl, j, soma(V(a, j), um()))
  # de baixo para cima
  for y in countdown(n - 1, 0):
    p = p -! ww
    rampas(bl, cast[Mapa](addr bm[y * nw]), nw, ww, r0, r1)
    let cauda = V(bl, fim)
    var j = 0
    while j < fim:
      let v = V(bl, j)
      S(p, j, mins(v, V(p, j)))
      S(bl, j, soma(v, um()))
      j += 32
    S(p, fim, mins(cauda, V(p, fim)))
    S(bl, fim, soma(cauda, um()))

# ---------------------------------------------------------------- leitura

proc ehDenso(ped: Bytes, ww, n: int): bool =
  ## amostra 1 linha a cada 8
  var
    cont = 0
    tot = 0
    y = 0
  while y < n:
    let p = ped +! (y * ww)
    porVetor(ww, j):
      cont += int(popc(cast[uint32](mm256_movemask_epi8(fontes(p, j)))))
    tot += ww
    y += 8
  cont * DensoInv > tot

proc mapear(ped, f: Bytes, ww, nw, n: int): bool =
  ## converte o pedaco, no proprio lugar, em mapa de bits (nw palavras por
  ## linha) e calcula f. Devolve se ha alguma fonte.
  let
    bm = cast[Mapa](ped)
    sobra = ww - 64 * (nw - 1)
    ultima = if sobra == 64: not 0'u64 else: (1'u64 shl sobra) - 1
  var algum = 0'u64
  template palavra(p: Bytes, i: int): uint64 =
    uint64(cast[uint32](mm256_movemask_epi8(fontes(p, 64 * i)))) or
      (uint64(cast[uint32](mm256_movemask_epi8(fontes(p, 64 * i + 32)))) shl 32)
  var
    p = ped
    o = 0
  for y in 0 ..< n:
    for i in 0 ..< nw - 1:
      let m = palavra(p, i)
      bm[o + i] = m
      algum = algum or m
    let m = palavra(p, nw - 1) and ultima
    bm[o + nw - 1] = m
    algum = algum or m
    o += nw
    p = p +! ww
  preencher(f, ww, -1)
  if algum != 0:
    for y in countdown(n - 1, 0):
      o -= nw
      for i in 0 ..< nw:
        var bits = bm[o + i]
        while bits != 0:
          f[i * 64 + int(ctz(bits))] = uint8(y)
          bits = bits and (bits - 1)
  algum != 0

proc distancia*(w, h: int) =
  let
    ww = max(w, 32)           # colunas extras (w < 32) nunca sao fontes
    nw = (ww + 63) shr 6
    np = (h + B - 1) div B
    ns = min(np, NS)
    tped = B * ww
    mem = bytes(reservar(64 + ns * tped + 64 + NS * LinF + 3 * LinT +
                         2 * LinF + B * nw * 8))
    anel = mem +! 64
    fs = anel +! (ns * tped + 64)
    a = fs +! (NS * LinF + Marg)
    pl = a +! LinT
    bl = pl +! LinT
    carry = bl +! (LinT - Marg)
    e = carry +! LinF
    bm = cast[Mapa](e +! LinF)
  var
    eDenso: array[NS, bool]
    temFonte: array[NS, bool]
    lidos = 0
    carryVazio = true
  preencher(a -! Marg, LinT, -1)
  preencher(pl -! Marg, LinT, -1)
  preencher(bl -! Marg, LinT, -1)
  preencher(carry, ww, -1)
  for k in 0 ..< np:
    while lidos < min(np, k + NS):
      let
        s = lidos mod NS
        ped = anel +! (s * tped)
        f = fs +! (s * LinF)
        n = min(B, h - lidos * B)
      if w >= 32:
        if not lerExato(ped, n * w): quit(1)
      else:
        preencher(ped, n * ww, 1)
        lerLinhas(ped, ww, w, n)
      eDenso[s] = ehDenso(ped, ww, n)
      if eDenso[s]:
        temFonte[s] = true
        if ww >= 128: primeiraFonteT(f, ped, ww, n, 4)
        else: primeiraFonteT(f, ped, ww, n, 1)
      else:
        temFonte[s] = mapear(ped, f, ww, nw, n)
      inc lidos
    let
      s = k mod NS
      ped = anel +! (s * tped)
      n = min(B, h - k * B)
    # e = distancia vertical da 1a linha do pedaco seguinte as fontes abaixo
    preencher(e, ww, -1)
    var abaixo = false
    for q in countdown(lidos - 1, k + 1):
      let
        t = q mod NS
        f = fs +! (t * LinF)
      abaixo = abaixo or temFonte[t]
      porVetor(ww, j):
        # via a: o vetor sobreposto nao pode somar 32 duas vezes
        S(a, j, mins(V(f, j), soma(V(e, j), mm256_set1_epi8(B))))
      copiar(e, a, ww)
    if eDenso[s]:
      denso(ped, carry, e, a, ww, n)
      carryVazio = false
    elif carryVazio and not abaixo and not temFonte[s]:
      preencher(ped, n * ww, -1)
    else:
      copiar(cast[Bytes](bm), ped, B * nw * 8)
      esparso(ped, carry, e, a, pl, bl, bm, nw, ww, n)
      carryVazio = false
    copiar(carry, ped +! ((n - 1) * ww), ww)
    if w >= 32: escrever(ped, n * w)
    else: escreverLinhas(ped, ww, w, n)
