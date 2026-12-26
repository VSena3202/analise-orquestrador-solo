## E/S direta por descritores (sem cópias intermediárias) e arena única reutilizável.
import std/posix
import simd

proc fail*() {.noreturn.} = exitnow(1)

proc readFull*(p: pointer, n: int): int =
  ## Lê até n bytes, tolerando leituras curtas de pipe; devolve o total lido.
  while result < n:
    let k = read(0, cast[Bytes](p) +! result, n - result)
    if k > 0: result += k
    elif k == 0: return
    elif errno != EINTR: fail()

proc readExact*(p: pointer, n: int) {.inline.} =
  if readFull(p, n) != n: fail()

proc writeAll*(p: pointer, n: int) =
  var done = 0
  while done < n:
    let k = write(1, cast[Bytes](p) +! done, n - done)
    if k > 0: done += k
    elif k < 0 and errno != EINTR: fail()

const MaxIov = 32

proc vectored(isRead: static bool, base: Bytes, stride, len, rows: int) =
  var iov {.noinit.}: array[MaxIov, IOVec]
  var first = 0
  while first < rows:
    let n = min(MaxIov, rows - first)
    for i in 0 ..< n:
      iov[i].iov_base = base +! (first + i) * stride
      iov[i].iov_len = csize_t(len)
    var i = 0
    while i < n:
      var k = when isRead: readv(0, addr iov[i], cint(n - i))
              else: writev(1, addr iov[i], cint(n - i))
      if k < 0:
        if errno == EINTR: continue
        fail()
      if k == 0: fail()
      if k == (n - i) * len and int(iov[i].iov_len) == len: break
      while i < n and k >= int(iov[i].iov_len):
        k -= int(iov[i].iov_len)
        inc i
      if k > 0:
        iov[i].iov_base = cast[Bytes](iov[i].iov_base) +! k
        iov[i].iov_len = csize_t(int(iov[i].iov_len) - k)
    first += n

proc readRows*(base: Bytes, stride, len, rows: int) =
  ## Lê linhas contíguas da entrada para destinos espaçados por stride.
  vectored(true, base, stride, len, rows)

proc writeRows*(base: Bytes, stride, len, rows: int) =
  vectored(false, base, stride, len, rows)

proc mapPages(n: int): pointer =
  result = mmap(nil, n, PROT_READ or PROT_WRITE, MAP_PRIVATE or MAP_ANONYMOUS, -1, 0)
  if result == MAP_FAILED: fail()

var
  arenaPtr: pointer
  arenaCap: int

proc arena*(n: int): Bytes =
  ## Bloco de trabalho do quadro atual. O conteúdo é indefinido. Só há um vivo por vez.
  if n > arenaCap:
    if arenaCap > 0: discard munmap(arenaPtr, arenaCap)
    arenaCap = roundUp(n, 4096)
    arenaPtr = mapPages(arenaCap)
  cast[Bytes](arenaPtr)

var
  chunks: array[8, pointer]        # mapeamentos de mesmo tamanho, para blocos sob demanda
  chunkCount, chunksUsed, chunkSize: int

proc resetChunks*(size: int) =
  ## Inicia um quadro que usará blocos de size bytes; reaproveita os que servirem.
  if size > chunkSize:
    for i in 0 ..< chunkCount: discard munmap(chunks[i], chunkSize)
    chunkCount = 0
    chunkSize = roundUp(size, 4096)
  chunksUsed = 0

proc newChunk*(): Bytes =
  if chunksUsed == chunkCount:
    if chunkCount == chunks.len: fail()
    chunks[chunkCount] = mapPages(chunkSize)
    inc chunkCount
  result = cast[Bytes](chunks[chunksUsed])
  inc chunksUsed

const ScratchCap* = 131072

proc cMalloc(n: csize_t): pointer {.importc: "malloc", header: "<stdlib.h>".}

var scratchPtr: pointer

proc scratch*(n: int): Bytes =
  ## Até ScratchCap bytes no heap inicial da libc, que já está mapeado de qualquer forma
  ## (o primeiro brk reserva 132 KiB). Mesmo bloco em todas as chamadas.
  if n > ScratchCap: fail()
  if scratchPtr == nil:
    scratchPtr = cMalloc(ScratchCap)
    if scratchPtr == nil: fail()
  cast[Bytes](scratchPtr)
