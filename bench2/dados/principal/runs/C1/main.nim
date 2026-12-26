## Processador de lotes binários para câmera monocromática (stdin -> stdout).
{.passL: "-static -Wl,--gc-sections -Wl,-z,noseparate-code -Wl,-z,norelro".}
{.passC: "-ffunction-sections -fdata-sections".}
import src/[ioutil, unfilter, blur, sobel, contrast, distance]

proc main() =
  var h {.noinit.}: array[6, uint8]
  while true:
    let got = readFull(addr h, 6)
    if got == 0: break
    if got != 6: fail()
    let
      r = int(h[1])
      w = int(h[2]) or int(h[3]) shl 8
      ht = int(h[4]) or int(h[5]) shl 8
    case h[0]
    of 1: unfilterFrame(w, ht)
    of 2: blurFrame(w, ht, r)
    of 3: sobelFrame(w, ht)
    of 4: contrastFrame(w, ht, r)
    of 5: distanceFrame(w, ht)
    else: fail()

main()
