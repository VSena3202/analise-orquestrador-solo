## Processador de lotes para câmera monocromática: stdin -> stdout.
import src/[simd, sysio, unfilter, boxmean, sobel, contrast, distance]

# Opções embutidas para que a linha de compilação oficial baste.
{.passC: "-mavx2 -mfma -ffunction-sections -fdata-sections -fno-stack-protector -fno-tree-loop-distribute-patterns -fno-asynchronous-unwind-tables".}
{.passL: "-static -nostartfiles -Wl,--gc-sections -Wl,--build-id=none".}

proc constantFrame(w, h: int, echoInput: bool) =
  ## Raio zero: a média é o próprio quadro e o contraste é nulo.
  const Block = 65536
  let buf = workArea(2 * Block)
  if not echoInput: fillRow(buf +! Block, 0, Block)
  var left = w * h
  while left > 0:
    let n = min(left, Block)
    if not readBytes(buf, n): quitNow(1)
    writeRows(if echoInput: buf else: buf +! Block, n, n, 1)
    left -= n

proc serve() =
  var header {.noinit.}: array[6, uint8]
  let p = cast[P8](addr header[0])
  while readBytes(p, 6):
    let
      r = int(p[1])
      w = int(p[2]) or int(p[3]) shl 8
      h = int(p[4]) or int(p[5]) shl 8
    case p[0]
    of 1: unfilter(w, h)
    of 2:
      if r == 0: constantFrame(w, h, true) else: boxMean(w, h, r)
    of 3: sobel(w, h)
    of 4:
      if r == 0: constantFrame(w, h, false) else: contrast(w, h, r)
    of 5: distance(w, h)
    else: quitNow(1)

# Entrada do processo sem a inicialização da libc: nada dela é usado além do
# invólucro `syscall`, e assim nem suas páginas nem suas instruções entram.
proc start() {.exportc: "_start", noreturn, codegenDecl:
    "__attribute__((used, noreturn, force_align_arg_pointer)) $# $#$#".} =
  serve()
  quitNow(0)
  while true: discard
