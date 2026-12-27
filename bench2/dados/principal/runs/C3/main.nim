## Processador de lotes binários da câmera. Protocolo e decisões no README.
import simd, cameraio, scalar, unfilter, sobel, blur, contrast, distance

# Binário estático: sem carregador dinâmico nem bibliotecas mapeadas.
{.passL: "-static".}

proc mallocTrim(pad: csize_t): cint {.importc: "malloc_trim", header: "<malloc.h>".}

proc main() =
  # A inicialização da libc reserva um heap que não será usado: devolve.
  discard mallocTrim(0)
  let fast = when defined(forceScalar): false else: hasAvx2()
  var hdr {.noinit.}: array[8, uint8]
  let p = cast[Bytes](addr hdr)
  while true:
    let got = readUpTo(p, 6)
    if got == 0: break
    if got != 6: quit(1)
    let op = int(hdr[0])
    let r = int(hdr[1])
    let w = int(hdr[2]) or int(hdr[3]) shl 8
    let h = int(hdr[4]) or int(hdr[5]) shl 8
    # Os núcleos vetoriais supõem linhas de ao menos quatro vetores.
    if not fast or w < 128: scalarFrame(op, r, w, h)
    else:
      case op
      of 1: unfilterFrame(w, h)
      of 2: blurFrame(w, h, r)
      of 3: sobelFrame(w, h)
      of 4: contrastFrame(w, h, r)
      else: distanceFrame(w, h)

main()
