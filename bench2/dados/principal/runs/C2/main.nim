## Processador de lotes de quadros monocromáticos: stdin -> stdout.
import src/[start, rowio, simd, op1, op2, op3, op4, op5]

proc copyFrame(n: int) =
  let a = scratch()
  var left = n
  while left > 0:
    let m = min(left, 65536)
    if not readExact(a, m): die()
    writeAll(a, m)
    left -= m

proc camera() {.exportc, cdecl.} =
  ## Chamada pelo ponto de entrada em src/start.nim.
  var h {.noinit.}: array[6, uint8]
  while readExact(adr h, 6):
    let
      r = int(h[1])
      W = int(h[2]) or int(h[3]) shl 8
      H = int(h[4]) or int(h[5]) shl 8
    case h[0]
    of 1: reconstruct(W, H)
    of 2:
      if r == 0: copyFrame(W * H) else: blur(W, H, r)
    of 3: sobel(W, H)
    of 4: localRange(W, H, r)
    of 5: distance(W, H)
    else: die()
