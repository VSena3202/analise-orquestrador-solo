## Entrada e saída por descritores, sem camadas intermediárias, e a arena
## estática compartilhada pelas operações (nunca duas ao mesmo tempo).
import std/posix

const
  maxSide* = 2048
  arenaSize* = 2_400_000
  outSize = 128 * 1024
  outSlack = 64          ## escritas vetoriais podem passar do fim da linha
  maxIov = 128

var
  arena* {.align: 64.}: array[arenaSize, uint8]
  outBuf {.align: 64.}: array[outSize + outSlack, uint8]
  outLen: int
  iov: array[maxIov, IOVec]

proc fail() {.noreturn.} = quit(1)

proc readUpTo(p: pointer, n: int): int =
  ## Lê n bytes, ou menos apenas se a entrada acabar.
  while result < n:
    let k = read(0, cast[pointer](cast[int](p) + result), n - result)
    if k > 0: result += k
    elif k == 0: return
    elif errno != EINTR: fail()

proc readExact*(p: pointer, n: int) =
  if readUpTo(p, n) != n: fail()

proc writeAll*(p: pointer, n: int) =
  var done = 0
  while done < n:
    let k = write(1, cast[pointer](cast[int](p) + done), n - done)
    if k > 0: done += k
    elif k < 0 and errno != EINTR: fail()

proc flushOut*() =
  if outLen > 0:
    writeAll(addr outBuf[0], outLen)
    outLen = 0

proc reserve*(n: int): pointer =
  ## Espaço para uma linha de n bytes; confirme com `commit`.
  if outLen + n > outSize: flushOut()
  addr outBuf[outLen]

proc commit*(n: int) = outLen += n

proc transferRows(p: pointer, stride, w, rows: int, input: static bool) =
  ## Linhas de w bytes separadas por `stride`; o núcleo salta o preenchimento.
  var y = 0
  while y < rows:
    let n = min(maxIov, rows - y)
    var q = cast[int](p) + y * stride
    for i in 0 ..< n:
      iov[i].iov_base = cast[pointer](q)
      iov[i].iov_len = csize_t(w)
      q += stride
    var i = 0
    while i < n:
      let k = when input: readv(0, addr iov[i], cint(n - i))
              else: writev(1, addr iov[i], cint(n - i))
      if k <= 0:
        if k < 0 and errno == EINTR: continue
        fail()
      if k == (n - i) * w and iov[i].iov_len == csize_t(w): break
      var left = csize_t(k)      # transferência parcial: retoma do ponto exato
      while i < n and left >= iov[i].iov_len:
        left -= iov[i].iov_len
        inc i
      if i < n:
        iov[i].iov_base = cast[pointer](cast[int](iov[i].iov_base) + int(left))
        iov[i].iov_len -= left
    y += n

proc readRows*(p: pointer, stride, w, rows: int) =
  if stride == w: readExact(p, w * rows)
  else: transferRows(p, stride, w, rows, true)

proc writeRows*(p: pointer, stride, w, rows: int) =
  if stride == w: writeAll(p, w * rows)
  else: transferRows(p, stride, w, rows, false)

proc readHeader*(op, r, w, h: var int): bool =
  var b {.noinit.}: array[6, uint8]
  let n = readUpTo(addr b[0], 6)
  if n == 0: return false
  if n != 6: fail()
  op = int(b[0])
  r = int(b[1])
  w = int(b[2]) or int(b[3]) shl 8
  h = int(b[4]) or int(b[5]) shl 8
  if op notin 1..5 or r > 63 or w notin 1..maxSide or h notin 1..maxSide:
    fail()
  true
