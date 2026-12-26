## Op 4: maximo - minimo na janela (2r+1)^2 recortada.
## Horizontal: a borda replicada nao altera max/min; a janela N = 2rh+1 e montada
## em passes de ate 5 vias, M_w[t] = max_j M_v[t + o_j], com vaos o_j <= v.
## Cada passe percorre varias linhas de mesmo stride como um vetor unico.
## Vertical: van Herk por blocos de N linhas. O bloco A guarda sufixos e o bloco
## B as linhas seguintes; a saida de um bloco inteiro e feita por faixas de
## colunas, com o prefixo de B em registrador. Linhas fora da imagem sao ignoradas.
import simd, bufio, arena

const
  Lote = 8           # linhas por passada horizontal
  MaxPassos = 8

template P(p: int): pointer = cast[pointer](p)
template U(p: int): ptr UncheckedArray[uint8] = cast[ptr UncheckedArray[uint8]](p)
template L(p: int): M256i = mm256_loadu_si256(P(p))
template G(p: int, v: M256i) = mm256_storeu_si256(P(p), v)
template maxi(a, b: M256i): M256i = mm256_max_epu8(a, b)
template mini(a, b: M256i): M256i = mm256_min_epu8(a, b)
proc primeiro[K: static int](src, dmax, dmin, len, d: int) =
  ## Primeiro passe: max e min compartilham os loads.
  var o {.noinit.}: array[K, int]
  for j in 0 ..< K:
    o[j] = src + (if K == 1: 0 else: j * d div (K - 1))
  var i = 0
  while i < len:
    var a = L(o[0] + i)
    var b = a
    when K > 1:
      for j in 1 ..< K:
        let v = L(o[j] + i)
        a = mm256_max_epu8(a, v)
        b = mm256_min_epu8(b, v)
    G(dmax + i, a)
    G(dmin + i, b)
    i += 32

proc seguinte[K: static int](smax, smin, dmax, dmin, len, d: int) =
  ## Um ponteiro por via: cada load usa so base + indice.
  var pa {.noinit.}, pb {.noinit.}: array[K, int]
  for j in 0 ..< K:
    let o = j * d div (K - 1)
    pa[j] = smax + o
    pb[j] = smin + o
  var i = 0
  while i < len:
    var a = L(pa[0] + i)
    var b = L(pb[0] + i)
    for j in 1 ..< K:
      a = maxi(a, L(pa[j] + i))
      b = mini(b, L(pb[j] + i))
    G(dmax + i, a)
    G(dmin + i, b)
    i += 32

type Plano = object
  n: int                                   # numero de passes
  k, d: array[MaxPassos, int]

proc tabelar(): array[128, uint8] =
  ## Primeiro passe k (2..5) que minimiza a soma de (k+1) com produto >= n.
  var custo: array[128, int]
  result[0] = 1
  result[1] = 1
  for n in 2 .. 127:
    custo[n] = high(int)
    for k in 2 .. 5:
      let c = k + 1 + custo[(n + k - 1) div k]
      if c < custo[n]:
        custo[n] = c
        result[n] = uint8(k)

const Vias = tabelar()

proc planeja(N: int): Plano =
  var w: array[MaxPassos + 1, int]
  w[0] = 1
  var falta = N
  while true:
    let k = int(Vias[falta])
    result.k[result.n] = k
    w[result.n + 1] = min(N, w[result.n] * k)
    result.d[result.n] = w[result.n + 1] - w[result.n]
    inc result.n
    falta = (falta + k - 1) div k
    if falta <= 1: break
proc horizontal(pl: Plano, src, tmp, passo, len, dmax, dmin: int) =
  ## `len` bytes a partir de src; `passo` e o tamanho de cada temporario.
  var smax = 0
  var smin = 0
  for i in 0 ..< pl.n:
    var emax = dmax
    var emin = dmin
    if i < pl.n - 1:
      emax = tmp + (i and 1) * 2 * passo
      emin = emax + passo
    let d = pl.d[i]
    if i == 0:
      case pl.k[0]
      of 1: primeiro[1](src, emax, emin, len, d)
      of 2: primeiro[2](src, emax, emin, len, d)
      of 3: primeiro[3](src, emax, emin, len, d)
      of 4: primeiro[4](src, emax, emin, len, d)
      else: primeiro[5](src, emax, emin, len, d)
    else:
      case pl.k[i]
      of 2: seguinte[2](smax, smin, emax, emin, len, d)
      of 3: seguinte[3](smax, smin, emax, emin, len, d)
      of 4: seguinte[4](smax, smin, emax, emin, len, d)
      else: seguinte[5](smax, smin, emax, emin, len, d)
    smax = emax
    smin = emin

proc sufixo(bloco, dmin, S, total, linhas: int) =
  ## Sufixo no lugar das `linhas` linhas do bloco.
  var x = 0
  let ult = bloco + (linhas - 1) * S
  template faixa(n: static[int]) =
    var a {.noinit.}, b {.noinit.}: array[n, M256i]
    for c in 0 ..< n:
      a[c] = L(ult + x + 32 * c)
      b[c] = L(ult + dmin + x + 32 * c)
    var q = ult + x - S
    var p = q + dmin
    var a2 {.noinit.}, b2 {.noinit.}: array[n, M256i]
    template linha(e, s: untyped, op: untyped, q: int) =
      for c in 0 ..< n:
        s[c] = op(e[c], L(q + 32 * c))
        G(q + 32 * c, s[c])
    template quatro(q, p: int) =
      linha(a, a2, maxi, q)
      linha(b, b2, mini, p)
      linha(a2, a, maxi, q - S)
      linha(b2, b, mini, p - S)
    for j in 0 ..< (linhas - 1) shr 2:
      quatro(q, p)
      quatro(q - 2 * S, p - 2 * S)
      q -= 4 * S
      p -= 4 * S
    if ((linhas - 1) and 2) != 0:
      quatro(q, p)
      q -= 2 * S
      p -= 2 * S
    if ((linhas - 1) and 1) != 0:
      linha(a, a2, maxi, q)
      linha(b, b2, mini, p)
  while x + 96 < total:
    faixa(4)
    x += 128
  while x < total:
    faixa(1)
    x += 32

proc saida(A, B, dst, dmin, Sr, S, total, mIni, mFim, nB: int, temA: static[bool]) =
  ## Linhas m em [mIni, mFim) do bloco: max(sufixo A[m], prefixo de B[0..m-1]).
  var x = 0
  template faixa(n: static[int]) =
    var a {.noinit.}, b {.noinit.}: array[n, M256i]
    for c in 0 ..< n:
      a[c] = mm256_setzero_si256()
      b[c] = mm256_set1_epi8(-1)
    var h = B + x               # prefixo (max)
    var hm = h + dmin           # prefixo (min)
    var u = A + x + mIni * Sr   # sufixo (max)
    var um = u + dmin           # sufixo (min)
    var o = dst + x
    template acumula() =
      for c in 0 ..< n:
        a[c] = maxi(a[c], L(h + 32 * c))
        b[c] = mini(b[c], L(hm + 32 * c))
      h += Sr
      hm += Sr
    template grava(va, vb: M256i, c, lin: int) =
      when temA:
        G(o + lin * S + 32 * c,
          mm256_subs_epu8(maxi(va, L(u + lin * Sr + 32 * c)),
                          mini(vb, L(um + lin * Sr + 32 * c))))
      else:
        G(o + lin * S + 32 * c, mm256_subs_epu8(va, vb))
    template avanca(lin: int) =
      u += lin * Sr
      um += lin * Sr
      o += lin * S
    template emite() =
      for c in 0 ..< n:
        grava(a[c], b[c], c, 0)
      avanca(1)
    for j in 0 ..< mIni - 1:
      acumula()
    var m = mIni
    if m == 0:
      emite()
      m = 1
    let meio = max(m, min(mFim, nB + 1))
    for j in 0 ..< (meio - m) shr 1:
      for c in 0 ..< n:
        let va = maxi(a[c], L(h + 32 * c))
        let vb = mini(b[c], L(hm + 32 * c))
        grava(va, vb, c, 0)
        a[c] = maxi(va, L(h + Sr + 32 * c))
        b[c] = mini(vb, L(hm + Sr + 32 * c))
        grava(a[c], b[c], c, 1)
      h += 2 * Sr
      hm += 2 * Sr
      avanca(2)
    if ((meio - m) and 1) != 0:
      acumula()
      emite()
    for j in meio ..< mFim:
      emite()
  while x + 96 < total:
    faixa(4)
    x += 128
  while x < total:
    faixa(1)
    x += 32

proc op4*(W, H, r: int) =
  let S = (W + 31) and not 31                 # stride da saida
  let base = cast[int](arena())
  if r == 0:
    let ent = base
    let zeros = base + Lote * S
    for i in countup(0, Lote * S - 32, 32): G(zeros + i, mm256_setzero_si256())
    var y = 0
    while y < H:
      let n = min(Lote, H - y)
      if not readRows(U(ent), S, W, n): quit(0)
      writeRows(U(zeros), S, W, n)
      y += n
    return
  let rh = min(r, W - 1)
  let rv = min(r, H - 1)
  let N = 2 * rv + 1
  let marg = if rh <= 32: 32 else: 64
  let Sr = S + 2 * marg                       # stride de entrada, temporarios e blocos
  let passo = Lote * Sr + 192
  let ent = base
  let tmp = ent + passo
  let dst = tmp + 4 * passo
  var A = dst + N * S + 64
  let dmin = N * Sr                           # bloco de min logo apos o de max
  var B = A + 2 * dmin + 64
  let pl = planeja(2 * rh + 1)

  var b = -1
  while b * N + rv < H:
    # filtra o bloco b+1
    let ini = (b + 1) * N
    let nB = max(0, min(N, H - ini))
    var feitas = 0
    while feitas < nB:
      let n = min(Lote, nB - feitas)
      if not readRows(U(ent + marg), Sr, W, n): quit(0)
      for i in 0 ..< n:
        let row = ent + i * Sr + marg
        let esq = mm256_set1_epi8(cast[int8](U(row)[0]))
        let dir = mm256_set1_epi8(cast[int8](U(row)[W - 1]))
        G(row - 32, esq)
        G(row + W, dir)
        if marg == 64:
          G(row - 64, esq)
          G(row + W + 32, dir)
      horizontal(pl, ent + marg - rh, tmp, passo, n * Sr,
                 B + feitas * Sr, B + dmin + feitas * Sr)
      feitas += n

    let y0 = b * N + rv
    let mIni = max(0, -y0)
    let mFim = min(N, H - y0)
    if mIni < mFim:
      if b < 0: saida(A, B, dst, dmin, Sr, S, S, mIni, mFim, nB, false)
      else: saida(A, B, dst, dmin, Sr, S, S, mIni, mFim, nB, true)
      writeRows(U(dst), S, W, mFim - mIni)

    if ini + rv < H:           # o bloco B ainda sera usado como sufixo
      sufixo(B, dmin, Sr, S, nB)
    swap(A, B)
    inc b
