## E/S direta: linhas lidas e escritas no lugar com readv/writev, sem cópias.
import simd, start

proc readExact*(a, n: int): bool =
  ## Lê n bytes; devolve false apenas em EOF antes do primeiro byte.
  var got = 0
  while got < n:
    let k = sysRead(a + got, n - got)
    if k == 0:
      if got == 0: return false
      die()
    got += k
  true

proc writeAll*(a, n: int) =
  var done = 0
  while done < n:
    done += sysWrite(a + done, n - done)

const MaxIov = 64
var iov {.noinit.}: array[MaxIov, IOVec]

proc rowsIO[wr: static bool](base, stride, width, count: int) =
  var a = base
  var left = count
  while left > 0:
    let m = min(left, MaxIov)
    left -= m
    for i in 0 ..< m:
      iov[i].base = a
      iov[i].len = width
      a += stride
    var total = m * width
    var i = 0
    while true:
      let k = when wr: sysWritev(addr iov[i], m - i)
              else: sysReadv(addr iov[i], m - i)
      if k == 0: die()                 # EOF no meio de um quadro
      total -= k
      if total == 0: break
      var n = k
      while n >= iov[i].len:
        n -= iov[i].len
        inc i
      iov[i].base += n
      iov[i].len -= n

proc readRows*(base, stride, width, count: int) = rowsIO[false](base, stride, width, count)
proc writeRows*(base, stride, width, count: int) = rowsIO[true](base, stride, width, count)

var bufBase, bufCap: int
proc buffer*(size: int): int =
  ## Região única e reaproveitada; a antiga é devolvida antes de crescer.
  if size > bufCap:
    if bufCap > 0: unmapPages(bufBase, bufCap)
    bufCap = (size + 4095) and not 4095
    bufBase = mapPages(bufCap)
  bufBase

## Rascunho compartilhado: só uma operação o usa por vez.
const ScratchSize* = 96 * 1024
var scratchMem* {.align: 64.}: array[ScratchSize, uint8]
template scratch*(): int = adr scratchMem

proc fill*(a, n: int, v: V) =
  ## Preenche ao menos n bytes, em múltiplos de 32.
  var i = 0
  while i < n:
    st(a + i, v)
    i += 32
