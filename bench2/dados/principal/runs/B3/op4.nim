## op 4: max-min da janela (2r+1)^2 recortada.
## Vertical: van Herk/Gil-Werman em blocos de kv linhas, em tiras de ate 4
## vetores. Horizontal: passos multiplicativos, plano fixado em compilacao.
## O recorte usa raios efetivos (r < dimensao) e vizinhos neutros.
import std/macros
import es, arena, simd

const
  Margem = 64        # inicio dos dados na linha intermediaria
  MinSaida = 8192   # bytes acumulados antes de cada escrita

macro vezes(v: untyped, n: static int, corpo: untyped): untyped =
  ## Desenrola `corpo` com v = 0 ..< n constante.
  result = newStmtList()
  for i in 0 ..< n:
    let val = newLit(i)
    result.add quote do:
      block:
        const `v` = `val`
        `corpo`

template ld(p: Bytes, o: int): M256i = mm256_loadu_si256(p +! o)
template st(p: Bytes, o: int, a: M256i) = mm256_storeu_si256(p +! o, a)
template maxu(a, b: M256i): M256i = mm256_max_epu8(a, b)
template minu(a, b: M256i): M256i = mm256_min_epu8(a, b)

# ---------------- horizontal ----------------

proc plano(k, L: int): tuple[custo, f: int] =
  ## Menor custo por vetor partindo de janelas de L; f=0 => passo final.
  let g = (k + L - 1) div L
  result = (2 * g + 2, 0)
  for f in 2 .. 4:
    if f * L <= k:
      let c = 2 * (f + 1) + plano(k, f * L).custo
      if c < result.custo: result = (c, f)

template emVetores(n: int, i, corpo: untyped) =
  ## corpo(i) para i = 0, 32, ... < n, desenrolado 4x.
  var base = 0
  while base + 128 <= n:
    vezes(u, 4):
      let i = base + u * 32
      corpo
    base += 128
  while base < n:
    let i = base
    corpo
    base += 32

proc passo[L, F: static int](mx, mn: Bytes, n: int) {.inline.} =
  ## janela L -> janela F*L, no lugar (leituras sempre a frente da escrita).
  emVetores(n, i):
    var a = ld(mx, i)
    var b = ld(mn, i)
    vezes(t, F - 1):
      a = maxu(a, ld(mx, i + (t + 1) * L))
      b = minu(b, ld(mn, i + (t + 1) * L))
    st(mx, i, a)
    st(mn, i, b)

proc ultimo[K, L: static int](mx, mn, sai: Bytes, w: int) {.inline.} =
  ## cobre K com G janelas sobrepostas de L e grava max-min.
  const G = (K + L - 1) div L
  emVetores(w, i):
    var a = ld(mx, i)
    var b = ld(mn, i)
    vezes(t, G - 1):
      const o = (t + 1) * (K - L) div (G - 1)
      a = maxu(a, ld(mx, i + o))
      b = minu(b, ld(mn, i + o))
    st(sai, i, mm256_sub_epi8(a, b))

proc cadeia[K, L: static int](mx, mn, sai: Bytes, w: int) {.inline.} =
  const F = plano(K, L).f
  when F > 0:
    passo[L, F](mx, mn, w + K - F * L)
    cadeia[K, L * F](mx, mn, sai, w)
  else:
    ultimo[K, L](mx, mn, sai, w)

proc horiz[R: static int](mx, mn, sai: Bytes, w: int) {.nimcall.} =
  cadeia[2 * R + 1, 1](mx, mn, sai, w)

type Horiz = proc (mx, mn, sai: Bytes, w: int) {.nimcall.}
var horizontais: array[64, Horiz]
vezes(r, 64):
  horizontais[r] = horiz[r]

# ---------------- vertical ----------------

template porTiras(largura: int, x, N, corpo: untyped) =
  ## largura multipla de 32; tiras de 4 vetores e o resto.
  var x = 0
  while x + 128 <= largura:
    block:
      const N = 4
      corpo
    x += 128
  case (largura - x) shr 5
  of 3:
    const N = 3
    corpo
  of 2:
    const N = 2
    corpo
  of 1:
    const N = 1
    corpo
  else: discard

template combina(N: static int, Atualiza: static bool, x: int) =
  ## `linhas` saidas de uma tira: sufixo do bloco anterior com o prefixo do atual.
  block:
    var a {.noinit.}, b {.noinit.}: array[N, M256i]
    vezes(v, N):
      if inicio:
        a[v] = mm256_setzero_si256()
        b[v] = mm256_set1_epi8(-1)
      else:
        a[v] = ld(px, x + v * 32)
        b[v] = ld(pn, x + v * 32)
    var
      s = x  # deslocamento nos buffers de bloco
      d = x  # deslocamento nas linhas intermediarias
    for j in 0 ..< linhas:
      vezes(v, N):
        st(ox, d + v * 32, maxu(a[v], ld(sx, s + v * 32)))
        st(oMn, d + v * 32, minu(b[v], ld(sn, s + v * 32)))
        when Atualiza:
          a[v] = maxu(a[v], ld(cru, s + v * 32))
          b[v] = minu(b[v], ld(cru, s + v * 32))
      s += S
      d += T
    vezes(v, N):
      st(px, x + v * 32, a[v])
      st(pn, x + v * 32, b[v])

proc combinaLote[Atualiza: static bool](
    sx, sn, cru, ox, oMn, px, pn: Bytes; S, T, linhas: int;
    inicio: bool) {.noinline.} =
  porTiras(S, x, N):
    combina(N, Atualiza, x)

proc sufixo[N: static int](cru, sx, sn: Bytes; passoL, k, a0, z: int) {.noinline.} =
  ## Sufixos das linhas [a0, z) de um bloco de k; fora disso sao neutras.
  ## sx fica adiante de cru no mesmo buffer: percorrer de baixo para cima.
  var a {.noinit.}, b {.noinit.}: array[N, M256i]
  vezes(v, N):
    a[v] = mm256_setzero_si256()
    b[v] = mm256_set1_epi8(-1)
  var o = (k - 1) * passoL
  template grava() =
    vezes(v, N):
      st(sx, o + v * 32, a[v])
      st(sn, o + v * 32, b[v])
    o -= passoL
  for i in z ..< k: grava()
  for i in a0 ..< z:
    vezes(v, N):
      a[v] = maxu(a[v], ld(cru, o + v * 32))
      b[v] = minu(b[v], ld(cru, o + v * 32))
    grava()
  for i in 0 ..< a0: grava()

# ---------------- quadro ----------------

proc zeros(n: int) =
  ## r = 0: consome o corpo e devolve zeros.
  const T = 1 shl 16
  let
    ent = bytes(reservar(2 * T))
    nulo = ent +! T
  zeroMem(nulo, T)
  var resta = n
  while resta > 0:
    let t = min(resta, T)
    if not lerExato(ent, t): quit(1)
    escrever(nulo, t)
    resta -= t

proc contraste*(w, h, r: int) =
  if r == 0:
    zeros(w * h)
    return
  let
    rh = min(r, w - 1)
    rv = min(r, h - 1)
    k = 2 * rv + 1
    S = (w + 31) and not 31                    # passo dos blocos
    T = (w + Margem + 224 + 31) and not 31     # passo das intermediarias
    c = min(k, clamp((1 shl 19) div S - 2 * k, 4, 16))  # linhas por lote
    capSaida = max(MinSaida, c * w)
    total = (k + c) * S + k * S + 2 * S + 2 * c * T + capSaida + 64
    crus = bytes(reservar(total))   # linhas cruas do bloco seguinte
    sufMx = crus +! c * S           # sufixos de max (c linhas adiante)
    sufMn = crus +! (k + c) * S
    preMx = sufMn +! k * S
    preMn = preMx +! S
    intMx = preMn +! S
    intMn = intMx +! c * T
    sai = intMn +! c * T
    fh = horizontais[rh]
    zero = mm256_setzero_si256()
    um = mm256_set1_epi8(-1)
  var usado = 0

  template ler(i, n: int) =
    lerLinhas(crus +! i * S, S, w, n)

  # bloco 0: linhas -rv .. rv
  block:
    let z = min(k, h + rv)
    ler(rv, z - rv)
    porTiras(S, x, N):
      sufixo[N](crus +! x, sufMx +! x, sufMn +! x, S, k, rv, z)

  var y0 = 0
  while y0 < h:
    let
      nout = min(k, h - y0)
      haProx = y0 + k < h
      validas = clamp(h - (y0 + k - rv), 0, k)  # linhas reais do bloco seguinte
      precisa = if haProx: validas else: min(validas, nout - 1)
    var
      lidas = 0
      j0 = 0
    while j0 < nout:
      let
        j1 = min(nout, j0 + c)
        ate = min(precisa, j0 + c)
        meio = clamp(validas, j0, j1)
      if ate > lidas:
        ler(lidas, ate - lidas)
        lidas = ate
      let o = j0 * S
      if meio > j0:
        combinaLote[true](sufMx +! o, sufMn +! o, crus +! o, intMx +! Margem,
                          intMn +! Margem, preMx, preMn, S, T, meio - j0,
                          j0 == 0)
      if j1 > meio:
        let
          om = meio * S
          d = (meio - j0) * T + Margem
        combinaLote[false](sufMx +! om, sufMn +! om, crus +! om, intMx +! d,
                           intMn +! d, preMx, preMn, S, T, j1 - meio, meio == 0)
      for j in 0 ..< j1 - j0:
        let
          mx = intMx +! j * T
          mn = intMn +! j * T
        # margens neutras (o passo anterior as altera)
        st(mx, 0, zero)
        st(mx, 32, zero)
        st(mx, Margem + w, zero)
        st(mx, Margem + w + 32, zero)
        st(mn, 0, um)
        st(mn, 32, um)
        st(mn, Margem + w, um)
        st(mn, Margem + w + 32, um)
        if usado + w > capSaida:
          escrever(sai, usado)
          usado = 0
        fh(mx +! (Margem - rh), mn +! (Margem - rh), sai +! usado, w)
        usado += w
      j0 = j1
    y0 += k
    if y0 < h:
      porTiras(S, x, N):
        sufixo[N](crus +! x, sufMx +! x, sufMn +! x, S, k, 0, validas)
  escrever(sai, usado)
