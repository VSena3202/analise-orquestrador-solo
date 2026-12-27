## E/S bruta em stdin/stdout (fd 0/1). Tolera parciais e EINTR; erro -> quit(1).

type IOVec {.importc: "struct iovec", header: "<sys/uio.h>", bycopy.} = object
  iov_base: pointer
  iov_len: csize_t

var
  errno {.importc, header: "<errno.h>".}: cint
  EINTR {.importc, header: "<errno.h>".}: cint

proc c_read(fd: cint, p: pointer, n: csize_t): int {.importc: "read", header: "<unistd.h>".}
proc c_write(fd: cint, p: pointer, n: csize_t): int {.importc: "write", header: "<unistd.h>".}
proc c_readv(fd: cint, v: ptr IOVec, n: cint): int {.importc: "readv", header: "<sys/uio.h>".}
proc c_writev(fd: cint, v: ptr IOVec, n: cint): int {.importc: "writev", header: "<sys/uio.h>".}

const Lote = 64
var iov: array[Lote, IOVec]

template desloc(p: pointer, off: int): pointer = cast[pointer](cast[int](p) +% off)

proc lerExato*(p: pointer, n: int): bool =
  ## false se EOF antes do 1o byte; EOF no meio => quit(1).
  var feito = 0
  while feito < n:
    let k = c_read(0, desloc(p, feito), csize_t(n - feito))
    if k > 0: feito += k
    elif k == 0:
      if feito == 0: return false
      quit(1)
    elif errno != EINTR: quit(1)
  return true

proc escrever*(p: pointer, n: int) =
  var feito = 0
  while feito < n:
    let k = c_write(1, desloc(p, feito), csize_t(n - feito))
    if k >= 0: feito += k
    elif errno != EINTR: quit(1)

proc lerResto(p: pointer, n: int) {.inline.} =
  if not lerExato(p, n): quit(1)

proc transferir(escrita: static bool, k: int): int {.inline.} =
  ## Um readv/writev dos k primeiros iov; repete em EINTR.
  while true:
    when escrita: result = c_writev(1, addr iov[0], cint(k))
    else: result = c_readv(0, addr iov[0], cint(k))
    if result > 0: return
    if result == 0 or errno != EINTR: quit(1)

template emLotes(escrita: static bool, w, n: int, linha: untyped) =
  ## `linha(i)` da o endereco da linha i. Transferencia parcial: completa a
  ## linha cortada com read/write simples e segue em lotes.
  var i = 0
  while i < n:
    let k = min(Lote, n - i)
    for j in 0 ..< k:
      iov[j].iov_base = linha(i + j)
      iov[j].iov_len = csize_t(w)
    let feito = transferir(escrita, k)
    if feito == k * w:
      i += k
    else:
      i += feito div w
      let resto = feito mod w
      if resto != 0:
        when escrita: escrever(desloc(linha(i), resto), w - resto)
        else: lerResto(desloc(linha(i), resto), w - resto)
        inc i

proc lerLinhas*(p: pointer, passo, w, n: int) =
  ## n linhas de w bytes em p + i*passo. EOF antes do fim => quit(1).
  if w <= 0 or n <= 0: return
  if passo == w:
    lerResto(p, w * n)
  else:
    template linha(i: int): pointer = desloc(p, i * passo)
    emLotes(false, w, n, linha)

proc escreverLinhas*(p: pointer, passo, w, n: int) =
  if w <= 0 or n <= 0: return
  if passo == w:
    escrever(p, w * n)
  else:
    template linha(i: int): pointer = desloc(p, i * passo)
    emLotes(true, w, n, linha)

proc escreverPonteiros*(ps: ptr UncheckedArray[pointer], w, n: int) =
  ## n linhas de w bytes em enderecos arbitrarios.
  if w <= 0: return
  template linha(i: int): pointer = ps[i]
  emLotes(true, w, n, linha)
