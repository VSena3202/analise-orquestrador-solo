{.passC: "-mavx2 -ffunction-sections -fdata-sections -fno-asynchronous-unwind-tables".}
{.passL: "-static -s -Wl,--gc-sections -Wl,-z,noseparate-code -Wl,--build-id=none".}

import es, op1, op2, op3, op4, op5

var cab: array[6, uint8]  # op, r, W u16le, H u16le

proc executar() =
  while lerExato(addr cab[0], cab.len):
    let
      r = int(cab[1])
      w = int(cab[2]) or (int(cab[3]) shl 8)
      h = int(cab[4]) or (int(cab[5]) shl 8)
    if w < 1 or w > 2048 or h < 1 or h > 2048: quit(1)
    case cab[0]
    of 1: reconstruir(w, h)
    of 2: suavizar(w, h, r)
    of 3: contorno(w, h)
    of 4: contraste(w, h, r)
    of 5: distancia(w, h)
    else: quit(1)

executar()
