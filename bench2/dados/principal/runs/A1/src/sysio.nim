## Entrada e saída diretas por descritor e memória anônima por quadro.
## Leituras vão direto para as linhas de trabalho, sem cópia intermediária.
import simd

{.push raises: [].}

type IoVec = object
  base: pointer
  len: csize_t

const MaxVec* = 256

# `syscall` da libc é uma rotina pura, sem estado: funciona sem a inicialização
# da biblioteca, que main.nim dispensa.
proc syscall(n: clong): clong {.importc, header: "<unistd.h>", varargs, raises: [].}

const
  NrRead = clong(0)
  NrWrite = clong(1)
  NrMmap = clong(9)
  NrMunmap = clong(11)
  NrReadv = clong(19)
  NrWritev = clong(20)
  NrExit = clong(231)

template sysRead(fd: int, p: pointer, n: int): int = int(syscall(NrRead, fd, p, n))
template sysWrite(fd: int, p: pointer, n: int): int = int(syscall(NrWrite, fd, p, n))
template sysReadv(fd: int, v: pointer, n: int): int = int(syscall(NrReadv, fd, v, n))
template sysWritev(fd: int, v: pointer, n: int): int = int(syscall(NrWritev, fd, v, n))

var vec {.noinit.}: array[MaxVec, IoVec]

proc quitNow*(code: int) {.noreturn, noinline.} =
  while true: discard syscall(NrExit, code)

proc fail*() {.noreturn, noinline.} = quitNow(1)

proc allocZ*(n: int): P =
  ## Páginas novas, garantidamente zeradas pelo sistema.
  ## (leitura e escrita, privadas e anônimas)
  let p = int(syscall(NrMmap, 0, n, 3, 0x22, -1, 0))
  if p == -1: fail()
  cast[P](p)

proc release*(p: P, n: int) = discard syscall(NrMunmap, p, n)

proc readFull*(p: pointer, n: int): bool =
  ## Falso somente em EOF antes do primeiro byte.
  var got = 0
  while got < n:
    let k = sysRead(0, p +! got, n - got)
    if k <= 0:
      if k == 0 and got == 0: return false
      fail()
    got += k
  true

proc writeFull*(p: pointer, n: int) =
  var put = 0
  while put < n:
    let k = sysWrite(1, p +! put, n - put)
    if k <= 0: fail()
    put += k

proc vecSet*(i: int, p: pointer, n: int) {.inline.} =
  vec[i].base = p
  vec[i].len = csize_t(n)

proc vecRun(cnt, total: int, wr: static bool) {.inline.} =
  ## Executa as `cnt` entradas, retomando transferências parciais de pipes.
  var i = 0
  var left = total
  while true:
    let k = when wr: sysWritev(1, addr vec[i], cnt - i)
            else: sysReadv(0, addr vec[i], cnt - i)
    if k <= 0: fail()
    left -= k
    if left == 0: return
    var d = k
    while d >= int(vec[i].len):
      d -= int(vec[i].len)
      inc i
    vec[i].base = vec[i].base +! d
    vec[i].len -= csize_t(d)

proc vecRead*(cnt, total: int) {.noinline.} = vecRun(cnt, total, false)
proc vecWrite*(cnt, total: int) {.noinline.} = vecRun(cnt, total, true)

proc readRows*(p: P, stride, w, n: int) =
  for i in 0 ..< n: vecSet(i, p +! i * stride, w)
  vecRead(n, n * w)

proc writeRows*(p: P, stride, w, n: int) =
  for i in 0 ..< n: vecSet(i, p +! i * stride, w)
  vecWrite(n, n * w)
