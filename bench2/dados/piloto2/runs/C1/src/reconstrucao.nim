## Operação 1. Frente de onda: 32 linhas por vez, a linha i atrasada i colunas,
## de modo que A, B e C de todas as pistas já estejam prontos em cada passo.
##
## O núcleo opera sobre complementos (255 - v): o Paeth é invariante a essa troca
## e o piso de (A+B)/2 vira a média com teto, que existe como instrução.
import simd, bufio

var
  topoCompl {.noinit.}: array[MaxLado + 128, uint8]  # linha acima da faixa
  rampa: array[64, uint8]         # 32 zeros seguidos de 32 bytes 0xFF

const
  Passo = MaxLado + 48            # entre linhas de saída: a sobra não colide
  Grupo = min(1024, CapOut div Passo) and not 31

type Mascaras = object
  semA, semB, semC, media: V    # 0xFF nas linhas em que o vizinho não conta

proc meioLadrilho[Inicio: static bool](
    src, w, w3, topo, dst: int, m: Mascaras, k0: int,
    esq, diag: var V) {.inline.} =
  ## Processa 16 passos. src, topo e dst já apontam para o passo inicial.
  var r {.noinit.}: array[16, V]
  carregarBloco(r, src, w, w3)
  transpor16(r)
  let ff = set8(255)
  var va = esq
  var vc = diag
  unroll(k, 16):
    let vb = alignr(va, perm128(va, load(topo + k - 31), 0x03), 15)
    let a = blend8(va or m.semA, avg8(va, vb), m.media)
    let b = vb or m.semB
    let c = vc or m.semC
    # Paeth em 8 bits: hi/lo são as distâncias de C aos extremos de {A,B}.
    let mn = min8(a, b)
    let mx = max8(a, b)
    let hi = subs8(mx, c)
    let lo = subs8(c, mn)
    let usaMx = eq8(max8(adds8(lo, lo), hi), hi)
    let usaMn = eq8(max8(adds8(hi, hi), lo), lo)
    let pred = blend8(blend8(c, mx, usaMx), mn, usaMn)
    vc = vb
    va = sub8(pred, r[k])
    when Inicio:
      va = va or load(cast[int](addr rampa[0]) + 31 - k0 - k)
    r[k] = va xor ff
  esq = va
  diag = vc
  transpor16(r)
  gravarBloco(r, dst, Passo - 1)

proc reconstruir*(w, h: int) =
  descarregar()
  for i in 32 ..< 64: rampa[i] = 255
  let
    w3 = 3 * w
    ff = set8(255)
    topo = cast[int](addr topoCompl[64])
  var
    filtros {.noinit.}: array[32, uint8]
    y = 0
    g = 0                         # linhas pendentes no grupo
  block:
    var x = -32
    while x < w:
      store(topo + x, ff)
      x += 32
  while y < h:
    let n = min(32, h - y)
    let p = consumir(n * (w + 1))
    if n < 32:
      for i in 0 ..< 32: filtros[i] = 0
    var q = p
    for i in 0 ..< n:
      filtros[i] = u8(q)
      q += w + 1
    let f = load(cast[int](addr filtros[0]))
    let f4 = eq8(f, set8(4))
    let m = Mascaras(
      semA: (eq8(f, set8(1)) or f4) xor ff,
      semB: (eq8(f, set8(2)) or f4) xor ff,
      semC: f4 xor ff,
      media: eq8(f, set8(3)))
    let dst = saida + g * Passo
    var esq = ff
    var diag = ff
    meioLadrilho[true](p + 1, w, w3, topo, dst, m, 0, esq, diag)
    meioLadrilho[true](p + 17, w, w3, topo + 16, dst + 16, m, 16, esq, diag)
    var x = 32
    let fim = w + n - 1
    while x < fim:
      meioLadrilho[false](p + 1 + x, w, w3, topo + x, dst + x, m, 0, esq, diag)
      x += 16
    let ult = dst + 31 * Passo
    x = 0
    while x < w:
      store(topo + x, load(ult + x) xor ff)
      x += 32
    g += n
    y += n
    if g >= Grupo or y >= h:
      escreverLinhas(saida, Passo, w, g)
      g = 0
