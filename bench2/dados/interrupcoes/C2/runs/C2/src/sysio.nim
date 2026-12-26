## E/S direta por chamadas de sistema e uma única área de trabalho anônima.
import simd
{.push raises: [].}

const
  SysRead = 0
  SysWrite = 1
  SysMmap = 9
  SysMunmap = 11
  SysReadv = 19
  SysWritev = 20
  SysExitGroup = 231
  MaxIov = 128

proc syscall(n: clong): clong {.importc, header: "<unistd.h>", varargs.}

type Iov = object
  base: int
  len: int

var
  iov {.noinit.}: array[MaxIov, Iov]
  iovN: int
  area: int
  areaLen: int

proc quitNow*(code: int) =
  discard syscall(SysExitGroup, clong(code))

proc workArea*(size: int): P8 =
  ## Área com ao menos `size` bytes. O conteúdo anterior não é preservado nem limpo.
  if size > areaLen:
    if areaLen > 0:
      discard syscall(SysMunmap, area, areaLen)
    areaLen = roundUp(size, 4096)
    area = syscall(SysMmap, 0.clong, areaLen, 3.clong, 0x22.clong, -1.clong, 0.clong)
    if area < 0: quitNow(1)
  cast[P8](area)

proc flat(num: int, p: P8, n: int): bool =
  ## read e write têm número igual ao do descritor usado (0 e 1).
  var done = 0
  while done < n:
    let got = syscall(clong(num), clong(num), cast[int](p) + done, n - done)
    if got <= 0: return false
    done += got
  true

proc readBytes*(p: P8, n: int): bool = flat(SysRead, p, n)

proc transfer(num: int) =
  ## Esgota a lista de iovecs, tolerando transferências parciais (pipes).
  let n = iovN
  iovN = 0
  var i = 0
  while i < n:
    var got = syscall(clong(num), clong(num - SysReadv), addr iov[i], clong(n - i))
    if got <= 0: quitNow(1)
    while i < n and got >= iov[i].len:
      got -= iov[i].len
      inc i
    if got > 0:
      iov[i].base += got
      iov[i].len -= got

proc push(num: int, p: P8, n: int) {.inline.} =
  iov[iovN] = Iov(base: cast[int](p), len: n)
  inc iovN
  if iovN == MaxIov: transfer(num)

proc queueRead*(p: P8, n: int) = push(SysReadv, p, n)
proc queueWrite*(p: P8, n: int) = push(SysWritev, p, n)
proc flushRead*() = transfer(SysReadv)
proc flushWrite*() = transfer(SysWritev)

proc readRows*(p: P8, stride, w, rows: int) =
  if stride == w:
    if not flat(SysRead, p, w * rows): quitNow(1)
  else:
    for i in 0 ..< rows: queueRead(p +! i * stride, w)
    flushRead()

proc writeRows*(p: P8, stride, w, rows: int) =
  if stride == w:
    if not flat(SysWrite, p, w * rows): quitNow(1)
  else:
    for i in 0 ..< rows: queueWrite(p +! i * stride, w)
    flushWrite()
{.pop.}
