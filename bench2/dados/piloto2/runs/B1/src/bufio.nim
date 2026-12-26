## E/S direta por syscalls, sem buffer intermediario.
## Entrada truncada no meio de um corpo e responsabilidade do chamador (retorno false).
type IoVec {.importc: "struct iovec", header: "<sys/uio.h>".} = object
  iov_base: pointer
  iov_len: csize_t

proc sysRead(fd: cint, p: pointer, n: csize_t): int {.importc: "read", header: "<unistd.h>".}
proc sysWrite(fd: cint, p: pointer, n: csize_t): int {.importc: "write", header: "<unistd.h>".}
proc readv(fd: cint, v: ptr IoVec, n: cint): int {.importc, header: "<sys/uio.h>".}
proc writev(fd: cint, v: ptr IoVec, n: cint): int {.importc, header: "<sys/uio.h>".}
var errno {.importc, header: "<errno.h>".}: cint
var EINTR {.importc, header: "<errno.h>".}: cint

const MaxIov = 256
var vetor {.noinit.}: array[MaxIov, IoVec]

proc readExact*(p: pointer, n: int): bool =
  ## Le exatamente n bytes; false se EOF (ou erro) antes de completar.
  var feito = 0
  while feito < n:
    let r = sysRead(0, cast[pointer](cast[int](p) + feito), csize_t(n - feito))
    if r > 0: feito += r
    elif r == 0 or errno != EINTR: return false
  true

proc writeAll*(p: pointer, n: int) =
  var feito = 0
  while feito < n:
    let r = sysWrite(1, cast[pointer](cast[int](p) + feito), csize_t(n - feito))
    if r > 0: feito += r
    elif errno != EINTR: quit(1)

template porLinhas(chamada: untyped, fd: cint, base: ptr UncheckedArray[uint8],
                   stride, rowLen, rows: int, falha: untyped) =
  var linha = 0   # primeira linha incompleta
  var desl = 0    # bytes ja transferidos dela
  while linha < rows:
    let k = min(rows - linha, MaxIov)
    for i in 0 ..< k:
      vetor[i].iov_base = addr base[(linha + i) * stride]
      vetor[i].iov_len = csize_t(rowLen)
    vetor[0].iov_base = addr base[linha * stride + desl]
    vetor[0].iov_len = csize_t(rowLen - desl)
    let r {.inject.} = chamada(fd, addr vetor[0], cint(k))
    if r > 0:
      let total = desl + r
      linha += total div rowLen
      desl = total mod rowLen
    elif r == 0 or errno != EINTR:
      falha

proc readRows*(base: ptr UncheckedArray[uint8], stride, rowLen, rows: int): bool {.discardable.} =
  ## Le `rows` linhas de `rowLen` bytes em base + i*stride; false se EOF antes do fim.
  if rows <= 0 or rowLen <= 0: return true
  if stride == rowLen: return readExact(base, rowLen * rows)
  porLinhas(readv, 0, base, stride, rowLen, rows):
    return false
  true

proc writeRows*(base: ptr UncheckedArray[uint8], stride, rowLen, rows: int) =
  if rows <= 0 or rowLen <= 0: return
  if stride == rowLen:
    writeAll(base, rowLen * rows)
    return
  porLinhas(writev, 1, base, stride, rowLen, rows):
    quit(1)
