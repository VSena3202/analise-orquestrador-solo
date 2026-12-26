## Raw stdin/stdout frame I/O (read/readv/write/writev) and the one pixel arena.
## Any I/O error, or EOF inside a frame, ends the process with quit(1).

type IoVec {.importc: "struct iovec", header: "<sys/uio.h>".} = object
  iov_base: pointer
  iov_len: csize_t

proc c_read(fd: cint; p: pointer; n: csize_t): int {.importc: "read", header: "<unistd.h>".}
proc c_write(fd: cint; p: pointer; n: csize_t): int {.importc: "write", header: "<unistd.h>".}
proc c_readv(fd: cint; v: ptr IoVec; n: cint): int {.importc: "readv", header: "<sys/uio.h>".}
proc c_writev(fd: cint; v: ptr IoVec; n: cint): int {.importc: "writev", header: "<sys/uio.h>".}
proc c_mmap(a: pointer; n: csize_t; prot, flags, fd: cint; off: int): pointer
  {.importc: "mmap", header: "<sys/mman.h>".}
proc c_munmap(a: pointer; n: csize_t): cint {.importc: "munmap", header: "<sys/mman.h>".}
var
  errno {.importc, header: "<errno.h>".}: cint
  EINTR {.importc, header: "<errno.h>".}: cint
  PROT_READ {.importc, header: "<sys/mman.h>".}: cint
  PROT_WRITE {.importc, header: "<sys/mman.h>".}: cint
  MAP_PRIVATE {.importc, header: "<sys/mman.h>".}: cint
  MAP_ANONYMOUS {.importc, header: "<sys/mman.h>".}: cint
  MAP_FAILED {.importc, header: "<sys/mman.h>".}: pointer

const
  IovMax = 256
  PageSize = 4096

var
  iov: array[IovMax, IoVec]
  arenaPtr: pointer
  arenaCap: int

proc readExact*(p: pointer; n: int): bool =
  ## Reads exactly n bytes from stdin. false only on EOF before the first byte.
  var done = 0
  while done < n:
    let r = c_read(0, cast[pointer](cast[uint](p) + uint(done)), csize_t(n - done))
    if r > 0: done += r
    elif r == 0:
      if done == 0: return false
      quit(1)
    elif errno != EINTR: quit(1)
  true

proc writeAll(p: pointer; n: int) =
  var done = 0
  while done < n:
    let r = c_write(1, cast[pointer](cast[uint](p) + uint(done)), csize_t(n - done))
    if r >= 0: done += r
    elif errno != EINTR: quit(1)

proc fill(row, stride: uint; len: csize_t; n: int): uint {.noinline.} =
  ## Separate proc so that everything stays in registers (~6 instr/row).
  var row = row
  for i in 0 ..< n:
    iov[i].iov_base = cast[pointer](row)
    iov[i].iov_len = len
    row += stride
  row

template vectorIo(sysv: untyped; fd: cint; p: ptr uint8; stride, len, count: int) =
  ## Each row's iovec is filled once; after a partial transfer only the first
  ## unfinished entry is adjusted (rows skipped by one division per syscall).
  var row = cast[uint](p)
  var left = count
  while left > 0:
    let batch = min(left, IovMax)
    row = fill(row, uint(stride), csize_t(len), batch)
    left -= batch
    var head = 0
    while head < batch:
      var r = sysv(fd, addr iov[head], cint(batch - head))
      if r <= 0:
        if r < 0 and errno == EINTR: continue
        quit(1)
      let first = int(iov[head].iov_len)
      if r >= first:
        r -= first
        inc head
        let whole = r div len
        head += whole
        r -= whole * len
      if r > 0:                       # then head < batch
        iov[head].iov_base = cast[pointer](cast[uint](iov[head].iov_base) + uint(r))
        iov[head].iov_len -= csize_t(r)

proc readRows*(p: ptr uint8; stride, len, count: int) =
  ## Reads `count` rows of `len` bytes into p + i*stride. Any EOF is quit(1).
  if len <= 0 or count <= 0: return
  if stride == len:
    if not readExact(p, len * count): quit(1)
  else:
    vectorIo(c_readv, 0, p, stride, len, count)

proc writeRows*(p: ptr uint8; stride, len, count: int) =
  ## Writes `count` rows of `len` bytes taken from p + i*stride to stdout.
  if len <= 0 or count <= 0: return
  if stride == len:
    writeAll(p, len * count)
  else:
    vectorIo(c_writev, 1, p, stride, len, count)

proc arena*(size: int): ptr uint8 =
  ## The process-wide page-aligned scratch region, at least `size` bytes.
  ## The pointer is valid only until the next call (growing unmaps the old map,
  ## so contents are lost; call once per frame with the total needed).
  ## Contents may be STALE data from an earlier frame: never assume zeros.
  if size > arenaCap:
    if arenaCap != 0: discard c_munmap(arenaPtr, csize_t(arenaCap))
    arenaCap = (size + PageSize - 1) and not (PageSize - 1)
    arenaPtr = c_mmap(nil, csize_t(arenaCap), PROT_READ or PROT_WRITE,
                      MAP_PRIVATE or MAP_ANONYMOUS, -1, 0)
    if arenaPtr == MAP_FAILED: quit(1)
  cast[ptr uint8](arenaPtr)
