## Operação 5. A distância Manhattan separa-se em uma varredura horizontal
## (feita com colunas transpostas, 32 linhas por vez) e duas verticais.
## Como 255 satura, uma linha só depende das 254 linhas seguintes.
import simd, bufio

const Alcance = 254

proc horizontal(src, w: int) =
  ## Ida: distância à fonte mais próxima à esquerda, em colunas de 32 linhas.
  let um = set8(1)
  let col = rascunho
  let w3 = 3 * w
  var d = set8(255)
  var x = 0
  while x < w:
    var r {.noinit.}: array[16, V]
    carregarBloco(r, src + x, w, w3)
    transpor16(r)
    unroll(k, 16):
      d = andnot(eq8(r[k], zero()), adds8(d, um))
      store(col + (x + k) * 32, d)
    x += 16
  let fim = (w + 31) and not 31
  for k in w ..< fim: store(col + k * 32, set8(255))

proc voltaEDescida(dst, w: int, primeira: bool) =
  ## Volta horizontal, transposição e varredura de cima para baixo.
  let um = set8(1)
  let ff = set8(255)
  let col = rascunho
  let w3 = 3 * w
  let w5 = 5 * w
  let w7 = 7 * w
  var temp {.noinit.}: array[32, V]
  let bloco = cast[int](addr temp[0])
  var d = ff
  var x = (w - 1) and not 31
  while x >= 0:
    for metade in countdown(1, 0):
      let c = col + (x + 16 * metade) * 32
      var r {.noinit.}: array[16, V]
      unroll(k, 16):
        d = min8(adds8(d, um), load(c + (15 - k) * 32))
        r[15 - k] = d
      transpor16(r)
      gravarBloco(r, bloco + 16 * metade, 32)
    var q = dst + x
    var v = if primeira: ff else: load(q - w)
    var t = bloco
    while t < bloco + 1024:
      template desce(k, destino: int) =
        v = min8(adds8(v, um), load(t + 32 * k))
        store(destino, v)
      desce(0, q)
      desce(1, q + w)
      desce(2, q + 2*w)
      desce(3, q + w3)
      desce(4, q + 4*w)
      desce(5, q + w5)
      desce(6, q + 2*w3)
      desce(7, q + w7)
      q += 8 * w
      t += 256
    x -= 32

proc subida(base, w, n: int) =
  ## Varredura de baixo para cima sobre n linhas contíguas.
  let um = set8(1)
  let w3 = 3 * w
  store(base + n * w, set8(255))
  var x = (w - 1) and not 31
  while x >= 0:
    var v = set8(255)
    let ini = base + x
    var q = ini + n * w     # logo abaixo da próxima linha a tratar
    template sobe(a: int) =
      v = min8(adds8(v, um), load(a))
      store(a, v)
    while q - ini >= 8 * w:
      unroll(g, 2):
        q -= 4 * w
        sobe(q + w3)
        sobe(q + 2*w)
        sobe(q + w)
        sobe(q)
    while q > ini:
      q -= w
      sobe(q)
    x -= 32

proc distanciar*(w, h: int) =
  var y = 0                 # linhas lidas do quadro
  if w * h <= CapOut:
    let dst = reservar(w * h)
    while y < h:
      let n = min(32, h - y)
      horizontal(consumir(n * w), w)
      voltaEDescida(dst + y * w, w, y == 0)
      y += n
    subida(dst, w, h)
    return
  descarregar()
  let cap = CapOut div w
  var f = 0                 # linhas retidas no buffer
  while true:
    while y < h and f + 32 <= cap:
      let n = min(32, h - y)
      horizontal(consumir(n * w), w)
      voltaEDescida(saida + f * w, w, y == 0)
      y += n
      f += n
    subida(saida, w, f)
    if y == h:
      escrever(saida, f * w)
      return
    let prontas = f - Alcance
    escrever(saida, prontas * w)
    copiar(saida, saida + prontas * w, Alcance * w)
    f = Alcance
