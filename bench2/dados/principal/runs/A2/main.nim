## Processador de lotes binários para câmera monocromática.
##
## O programa só precisa de chamadas de sistema, então é ligado estaticamente e
## começa direto em `_start`: a libc e o runtime do Nim nunca são inicializados,
## o que reduz bastante a memória mapeada. Nenhum módulo depende de código de
## inicialização, de coletor, de exceções ou de alocador.

import src/[io, distance, reconstruct, contour, contrast, smooth]

{.passC: "-ffunction-sections -fdata-sections".}
{.passL: "-static -nostartfiles -Wl,--gc-sections,-z,noseparate-code,--build-id=none".}
{.passL: "-Wl,--defsym=calloc=0,--defsym=realloc=0,--defsym=free=0,--defsym=exit=0,--defsym=raise=0,--defsym=signal=0,--defsym=fwrite=0,--defsym=fflush=0,--defsym=stderr=0,--defsym=strlen=0,--defsym=memcpy=0,--defsym=memset=0".}

proc run() {.noinline.} =
  var header {.noinit.}: array[6, uint8]
  while true:
    let got = readUpTo(cast[int](addr header), 6)
    if got == 0: return
    if got != 6: fail()
    let
      r = int(header[1])
      w = int(header[2]) or int(header[3]) shl 8
      h = int(header[4]) or int(header[5]) shl 8
    if w notin 1 .. 2048 or h notin 1 .. 2048 or r > 63: fail()
    case header[0]
    of 1: reconstruct(w, h)
    of 2: smooth(w, h, r)
    of 3: contour(w, h)
    of 4: contrast(w, h, r)
    of 5: distance(w, h)
    else: fail()

proc start() {.exportc: "_start", noreturn,
    codegenDecl: "__attribute__((force_align_arg_pointer)) $# $#$#".} =
  setupThreadArea()
  run()
  exit(0)
