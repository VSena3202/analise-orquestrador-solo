## Entrada e saída em blocos sobre read/write/writev, com folgas nas bordas
## dos buffers para que os núcleos vetoriais possam ler e gravar vetores inteiros.
import std/posix
import simd

const
  MaxLado* = 2048
  FolgaIni = 128
  FolgaIn = 33 * 2049 + 64
  FolgaOut = 33 * 2048 + 64
  CapIn = 384 * 1024
  CapOut* = 1024 * 1024
  CapRasc = 2 * 127 * 4160 + 4096

var
  bufIn {.align(64), noinit.}: array[FolgaIni + CapIn + FolgaIn, uint8]
  bufOut {.align(64), noinit.}: array[FolgaIni + CapOut + FolgaOut, uint8]
  bufRasc {.align(64), noinit.}: array[CapRasc, uint8]
  posIn, fimIn: int
  posOut: int

template baseIn: int = cast[int](addr bufIn[FolgaIni])
template saida*: int = cast[int](addr bufOut[FolgaIni])
template rascunho*: int =
  ## Área de trabalho compartilhada; cada operação inicializa o que usa.
  cast[int](addr bufRasc[0])
template byteAt*(p, i: int): int = px(p + i)

proc copiar*(dst, src, n: int) =
  ## Cópia ascendente em vetores; pode exceder n em até 31 bytes.
  var i = 0
  while i < n:
    store(dst + i, load(src + i))
    i += 32

proc completar(n: int): bool =
  ## Garante n bytes contíguos em posIn; falso se a entrada acabar antes.
  if posIn + n > CapIn:
    let resto = fimIn - posIn
    copiar(baseIn, baseIn + posIn, resto)
    posIn = 0
    fimIn = resto
  while fimIn - posIn < n:
    let k = read(0, cast[pointer](baseIn + fimIn), CapIn - fimIn)
    if k > 0: fimIn += k
    elif k == 0: return false
    elif errno != EINTR: quit(1)
  true

proc consumir*(n: int): int {.inline.} =
  ## Endereço dos próximos n bytes, válidos até a chamada seguinte.
  if fimIn - posIn < n:
    if not completar(n): quit(1)
  result = baseIn + posIn
  posIn += n

proc lerCabecalho*(): int =
  ## Endereço do cabeçalho ou 0 no fim da entrada.
  if fimIn - posIn < 6 and not completar(6):
    if fimIn != posIn: quit(1)
    return 0
  consumir(6)

proc escrever*(p, n: int) =
  var p = p
  var n = n
  while n > 0:
    let k = write(1, cast[pointer](p), n)
    if k > 0:
      p += k
      n -= k
    elif errno != EINTR: quit(1)

proc descarregar*() =
  escrever(saida, posOut)
  posOut = 0

proc reservar*(n: int): int {.inline.} =
  ## Reserva n bytes de saída (n <= CapOut), descarregando se preciso.
  if posOut + n > CapOut: descarregar()
  result = saida + posOut
  posOut += n

var iov {.noinit.}: array[1024, IOVec]

proc escreverLinhas*(base, passo, largura, linhas: int) =
  ## Grava até 1024 linhas não contíguas com writev, sem recopiá-las.
  var p = base
  for i in 0 ..< linhas:
    iov[i].iov_base = cast[pointer](p)
    iov[i].iov_len = csize_t(largura)
    p += passo
  var i = 0
  while i < linhas:
    var k = writev(1, addr iov[i], cint(linhas - i))
    if k < 0:
      if errno != EINTR: quit(1)
      continue
    if k == largura * (linhas - i): return
    while i < linhas and k >= int(iov[i].iov_len):
      k -= int(iov[i].iov_len)
      inc i
    if k > 0:
      iov[i].iov_base = cast[pointer](cast[int](iov[i].iov_base) + k)
      iov[i].iov_len = csize_t(int(iov[i].iov_len) - k)
