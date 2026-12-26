## Operação 4. Extremos horizontais por janelas sobrepostas crescentes e
## verticais por blocos (van Herk / Gil-Werman). Fora da imagem valem os
## elementos neutros: 0 para o máximo e 255 para o mínimo.
import simd, bufio

const
  Meia = 2080               # bytes de uma linha de máximos (ou de mínimos)
  Passo = 2 * Meia

type
  Etapa = object
    termos: int             # vetores extras combinados
    janela: int             # tamanho da janela resultante
    des: array[6, int]
  Plano = object
    n: int
    et: array[8, Etapa]

var temp {.align(64), noinit.}: array[MaxLado + 256, uint8]

proc planejar(w: int): Plano =
  ## Decomposição de menor custo: cada etapa leva a janela n a até n*(k+1),
  ## custando k+2 instruções vetoriais mais a sobrecarga do laço.
  var custo, melhor {.noinit.}: array[128, int]
  custo[1] = 0
  for m in 2 .. w:
    custo[m] = 1000000
    for k in 1 .. 6:
      let n = (m + k) div (k + 1)
      let c = custo[n] + 2*k + 6
      if c < custo[m]:
        custo[m] = c
        melhor[m] = k
  var m = w
  var tam {.noinit.}: array[8, int]
  result.n = 0
  while m > 1:
    tam[result.n] = m
    inc result.n
    m = (m + melhor[m]) div (melhor[m] + 1)
  var n = 1
  for i in 0 ..< result.n:
    let alvo = tam[result.n - 1 - i]
    let k = melhor[alvo]
    result.et[i].termos = k
    result.et[i].janela = alvo
    for t in 0 ..< k: result.et[i].des[t] = min((t + 1) * n, alvo - n)
    n = alvo

proc combinar[K: static int, Max: static bool](src, dst, len: int, e: Etapa) =
  template op(a, b: V): V =
    when Max: max8(a, b) else: min8(a, b)
  var s {.noinit.}: array[6, int]
  unroll(t, 6):
    when t < K: s[t] = src + e.des[t]
  template bloco(x: int) =
    var v = load(src + x)
    unroll(t, 6):
      when t < K: v = op(v, load(s[t] + x))
    store(dst + x, v)
  var x = 0
  while x + 64 <= len:
    bloco(x)
    bloco(x + 32)
    x += 64
  while x < len:
    bloco(x)
    x += 32

proc horizontal[Max: static bool](p: Plano, src, dst, total: int) =
  var s = src
  for i in 0 ..< p.n:
    let d = if i == p.n - 1: dst else: cast[int](addr temp[0])
    let len = total + 1 - p.et[i].janela
    case p.et[i].termos
    of 1: combinar[1, Max](s, d, len, p.et[i])
    of 2: combinar[2, Max](s, d, len, p.et[i])
    of 3: combinar[3, Max](s, d, len, p.et[i])
    of 4: combinar[4, Max](s, d, len, p.et[i])
    of 5: combinar[5, Max](s, d, len, p.et[i])
    else: combinar[6, Max](s, d, len, p.et[i])
    s = d

proc margens(p, w, r: int, v: V) {.inline.} =
  store(p - 32, v)
  store(p + w, v)
  if r > 32:
    store(p - 64, v)
    store(p + w + 32, v)

proc neutras(dst, w: int) =
  let ff = set8(255)
  var x = 0
  while x < w:
    store(dst + x, zero())
    store(dst + Meia + x, ff)
    x += 32

proc vertical(cur, prox, dst, w, jan, nout: int) =
  ## Sufixos do bloco atual combinados com prefixos do próximo, por faixas
  ## de 32 colunas da direita para a esquerda (a sobra à direita é regravada).
  var x = (w - 1) and not 31
  while x >= 0:
    var mx = zero()
    var mn = set8(255)
    template sufixo(q: int) =
      mx = max8(mx, load(q))
      mn = min8(mn, load(q + Meia))
      store(q, mx)
      store(q + Meia, mn)
    var q = cur + x + jan * Passo
    let ini = cur + x
    while q - ini >= 4 * Passo:
      unroll(k, 4): sufixo(q - (k + 1) * Passo)
      q -= 4 * Passo
    while q > ini:
      q -= Passo
      sufixo(q)
    mx = zero()
    mn = set8(255)
    var a = ini
    var b = prox + x
    var d = dst + x
    template linhaSaida(k, dd: int) =
      store(dd, sub8(max8(mx, load(a + k * Passo)),
                     min8(mn, load(a + k * Passo + Meia))))
      mx = max8(mx, load(b + k * Passo))
      mn = min8(mn, load(b + k * Passo + Meia))
    let fim4 = d + (nout and not 3) * w
    let fim = d + nout * w
    let w3 = 3 * w
    while d < fim4:
      linhaSaida(0, d)
      linhaSaida(1, d + w)
      linhaSaida(2, d + 2*w)
      linhaSaida(3, d + w3)
      d += 4 * w
      a += 4 * Passo
      b += 4 * Passo
    while d < fim:
      linhaSaida(0, d)
      d += w
      a += Passo
      b += Passo
    x -= 32

proc contrastar*(w, h, r: int) =
  if r == 0:
    for y in 0 ..< h:
      discard consumir(w)
      let d = reservar(w)
      var x = 0
      while x < w:
        store(d + x, zero())
        x += 32
    return
  let
    jan = 2*r + 1
    plano = planejar(jan)
    total = w + 2*r
    ff = set8(255)
  var
    cur = rascunho
    prox = rascunho + 127 * Passo
    lidas = 0
  template lerLinha(dst: int) =
    let p = consumir(w)
    inc lidas
    let g0 = load(p + w)    # início da linha seguinte, restaurado depois
    let g1 = load(p + w + 32)
    margens(p, w, r, zero())
    horizontal[true](plano, p - r, dst, total)
    margens(p, w, r, ff)
    horizontal[false](plano, p - r, dst + Meia, total)
    store(p + w, g0)
    store(p + w + 32, g1)
  template preencher(base, de, ate: int) =
    for j in de ..< ate:
      let q = base + j * Passo
      if lidas < h: lerLinha(q)
      else: neutras(q, w)
  for j in 0 ..< r: neutras(cur + j * Passo, w)
  preencher(cur, r, jan)
  var y = 0
  while y < h:
    let nout = min(jan, h - y)
    preencher(prox, 0, (if h - y > jan: jan else: nout))
    vertical(cur, prox, reservar(nout * w), w, jan, nout)
    swap(cur, prox)
    y += nout
