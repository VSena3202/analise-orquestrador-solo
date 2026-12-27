## E/S sem cópias intermediárias e arena única de trabalho.
import std/posix
import simd

proc readUpTo*(p: Bytes, n: int): int =
  ## Lê até n bytes, parando antes só em EOF.
  while result < n:
    let k = read(0, p +! result, n - result)
    if k > 0: result += k
    elif k == 0: break
    elif errno != EINTR: quit(1)

proc readFull*(p: Bytes, n: int) =
  if readUpTo(p, n) != n: quit(1)

proc writeFull*(p: Bytes, n: int) =
  var done = 0
  while done < n:
    let k = write(1, p +! done, n - done)
    if k > 0: done += k
    elif k == 0 or errno != EINTR: quit(1)

var
  arenaPtr: pointer
  arenaLen = 0

proc arena*(n: int): Bytes =
  ## Devolve ao menos n bytes de conteúdo indefinido. Invalida a arena anterior,
  ## liberada antes do novo mapeamento para não somar os dois no pico.
  if n > arenaLen:
    if arenaLen > 0: discard munmap(arenaPtr, arenaLen)
    arenaLen = (n + 4095) and not 4095
    arenaPtr = mmap(nil, arenaLen, PROT_READ or PROT_WRITE,
                    MAP_PRIVATE or MAP_ANONYMOUS, -1, 0)
    if arenaPtr == MAP_FAILED: quit(1)
  cast[Bytes](arenaPtr)
