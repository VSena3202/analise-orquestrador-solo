## Processador de lotes binários para câmera monocromática (stdin -> stdout).
import camera/[bio, reconstruct, smooth, edges, contrast, distance, portable]

# Binário estático: dispensa o carregador dinâmico e o mapeamento da libc.
{.passL: "-static".}

proc cpuInit() {.importc: "__builtin_cpu_init", nodecl.}
proc cpuSupports(feature: cstring): cint {.importc: "__builtin_cpu_supports", nodecl.}

proc main() =
  cpuInit()
  let vector = not defined(portableOnly) and cpuSupports("avx2") != 0
  var op, r, w, h: int
  while readHeader(op, r, w, h):
    if not vector:
      portableFrame(op, r, w, h)
      continue
    case op
    of 1: reconstruct(w, h)
    of 2: smooth(w, h, r)
    of 3: contour(w, h)
    of 4: localContrast(w, h, r)
    else: distance(w, h)
  flushOut()

main()
