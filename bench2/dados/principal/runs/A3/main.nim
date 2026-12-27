## Processador de lotes para câmera monocromática. Lê quadros de stdin até EOF.
{.localPassC: "-mincoming-stack-boundary=3".}   # ver src/startup.nim

import src/[startup, simd, rowio, unfilter, smooth, sobel, contrast, distance]

proc main() =
  initMultipliers()
  var hdr: array[6, uint8]
  while readAll(addr hdr[0], 6) == 6:
    let
      r = int(hdr[1])
      w = int(hdr[2]) or int(hdr[3]) shl 8
      h = int(hdr[4]) or int(hdr[5]) shl 8
    if w == 0 or h == 0: continue
    case hdr[0]
    of 1: unfilter(w, h)
    of 2: smooth(w, h, r)
    of 3: sobel(w, h)
    of 4: contrast(w, h, r)
    of 5: distance(w, h)
    else: die()

runAsProgram(main)
