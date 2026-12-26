## E/S bruta (read/write/readv/writev) e a arena única do programa.
## Qualquer erro de E/S, inclusive EOF no meio de um bloco, encerra com quit(1).
import std/posix

type
  Bytes* = ptr UncheckedArray[uint8]
  IoVec {.importc: "struct iovec", header: "<sys/uio.h>".} = object
    iov_base: pointer
    iov_len: csize_t

proc readv(fd: cint, iov: ptr IoVec, cnt: cint): int {.importc, header: "<sys/uio.h>".}
proc writev(fd: cint, iov: ptr IoVec, cnt: cint): int {.importc, header: "<sys/uio.h>".}

const MaxIov = 256
var
  iovs: array[MaxIov, IoVec]
  arenaPtr: Bytes
  arenaCap: int

signal(SIGPIPE, SIG_IGN) # pipe fechado vira EPIPE, logo exit 1

proc readExact*(p: pointer, n: int): bool =
  ## Lê exatamente n bytes. false se EOF antes do primeiro byte.
  var got = 0
  while got < n:
    let k = int(posix.read(0, cast[pointer](cast[uint](p) + uint(got)), n - got))
    if k > 0: got += k
    elif k == 0:
      if got == 0: return false
      quit(1)
    elif errno != EINTR: quit(1)
  true

proc writeAll*(p: pointer, n: int) =
  var done = 0
  while done < n:
    let k = int(posix.write(1, cast[pointer](cast[uint](p) + uint(done)), n - done))
    if k > 0: done += k
    elif k == 0 or errno != EINTR: quit(1)

proc vectored(writing: bool, base: pointer, stride, rowBytes, rows: int) =
  var row = 0
  var row0 = cast[uint](base)
  while row < rows:
    let cnt = min(rows - row, MaxIov)
    for i in 0 ..< cnt:
      iovs[i].iov_base = cast[pointer](row0)
      iovs[i].iov_len = csize_t(rowBytes)
      row0 += uint(stride)
    row += cnt
    var first = 0
    while first < cnt:
      let k = if writing: writev(1, addr iovs[first], cint(cnt - first))
              else: readv(0, addr iovs[first], cint(cnt - first))
      if k > 0:
        var left = csize_t(k)
        while first < cnt and left >= iovs[first].iov_len:
          left -= iovs[first].iov_len
          inc first
        if left > 0:
          iovs[first].iov_base = cast[pointer](cast[uint](iovs[first].iov_base) + uint(left))
          iovs[first].iov_len -= left
      elif k == 0 or errno != EINTR: quit(1)

proc readRows*(base: pointer, stride, rowBytes, rows: int) =
  ## Lê `rows` linhas de `rowBytes` bytes, separadas por `stride` no destino.
  if rowBytes <= 0 or rows <= 0: return
  if stride == rowBytes:
    if not readExact(base, rowBytes * rows): quit(1)
  else:
    vectored(false, base, stride, rowBytes, rows)

proc writeRows*(base: pointer, stride, rowBytes, rows: int) =
  if rowBytes <= 0 or rows <= 0: return
  if stride == rowBytes: writeAll(base, rowBytes * rows)
  else: vectored(true, base, stride, rowBytes, rows)

proc arena*(size: int): Bytes =
  ## Região anônima alinhada a página com >= size bytes. Chame uma vez por quadro
  ## com o total e reparta. O conteúdo NÃO é garantidamente zerado (a região é
  ## reutilizada) e ponteiros de chamadas anteriores ficam inválidos.
  if size > arenaCap or arenaPtr == nil:
    if arenaPtr != nil and munmap(arenaPtr, arenaCap) != 0: quit(1)
    let cap = (max(size, 1) + 4095) and not 4095
    let p = mmap(nil, cap, PROT_READ or PROT_WRITE, MAP_PRIVATE or MAP_ANONYMOUS, -1, 0)
    if p == MAP_FAILED: quit(1)
    arenaPtr = cast[Bytes](p)
    arenaCap = cap
  arenaPtr
