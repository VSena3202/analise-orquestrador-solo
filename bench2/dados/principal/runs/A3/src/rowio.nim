## E/S sem cópias: linhas são lidas e escritas direto no lugar com readv/writev,
## e a memória de trabalho vem de mmap (tamanho exato, já zerada, sem folga).
##
## As chamadas passam por syscall(2): os invólucros de read/readv/writev são pontos de
## cancelamento e trariam a maquinaria de threads da libc para o executável estático.
import std/posix

const MaxIov* = 1024
var iov: array[MaxIov, IOVec]

{.push header: "<sys/syscall.h>".}
var
  SYS_read {.importc.}: clong
  SYS_readv {.importc.}: clong
  SYS_writev {.importc.}: clong
  SYS_mmap {.importc.}: clong
  SYS_munmap {.importc.}: clong
  SYS_exit_group {.importc.}: clong
{.pop.}
proc syscall(n: clong): clong {.importc, varargs, header: "<unistd.h>".}

proc finish*(code: int) {.noreturn, noinline.} =
  while true: discard syscall(SYS_exit_group, clong(code))

proc die*() {.noreturn, noinline.} = finish(1)

proc readAll*(p: pointer, n: int): int =
  ## Lê até n bytes; devolve menos apenas em EOF.
  while result < n:
    let k = int(syscall(SYS_read, clong(0), cast[pointer](cast[int](p) + result), clong(n - result)))
    if k > 0: result += k
    elif k == 0: return
    elif errno != EINTR: die()

proc setRow*(i: int, p: pointer, len: int) {.inline.} =
  iov[i].iov_base = p
  iov[i].iov_len = csize_t(len)

proc transfer(n, len: int, reading: static bool) =
  ## Move n linhas de len bytes descritas em iov, tolerando transferências parciais.
  var first = 0
  while first < n:
    var k = when reading: int(syscall(SYS_readv, clong(0), addr iov[first], clong(n - first)))
            else: int(syscall(SYS_writev, clong(1), addr iov[first], clong(n - first)))
    if k <= 0:
      if k < 0 and errno == EINTR: continue
      die()
    if first == 0 and k == n * len: return
    while first < n and k >= int(iov[first].iov_len):
      k -= int(iov[first].iov_len)
      inc first
    if k > 0:
      iov[first].iov_base = cast[pointer](cast[int](iov[first].iov_base) + k)
      iov[first].iov_len = csize_t(int(iov[first].iov_len) - k)

proc readIov*(n, len: int) = transfer(n, len, true)
proc writeIov*(n, len: int) = transfer(n, len, false)

proc setRows(p: pointer, stride, len, n: int) {.inline.} =
  var a = p
  for i in 0..<n:
    setRow(i, a, len)
    a = cast[pointer](cast[int](a) + stride)

proc readRows*(p: pointer, stride, len, n: int) =
  if n > 0:
    setRows(p, stride, len, n)
    transfer(n, len, true)

proc writeRows*(p: pointer, stride, len, n: int) =
  if n > 0:
    setRows(p, stride, len, n)
    transfer(n, len, false)

proc mapMem*(n: int): pointer =
  let r = syscall(SYS_mmap, clong(0), clong(n), clong(PROT_READ or PROT_WRITE),
                  clong(MAP_PRIVATE or MAP_ANONYMOUS), clong(-1), clong(0))
  if r == -1: die()
  cast[pointer](r)

proc unmapMem*(p: pointer, n: int) = discard syscall(SYS_munmap, p, clong(n))
