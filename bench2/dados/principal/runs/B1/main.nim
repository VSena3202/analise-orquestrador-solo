{.passC: "-mavx2 -mfma -flto -ffunction-sections -fdata-sections".}
{.passL: "-static -flto -Wl,--gc-sections,-z,noseparate-code".}

import src/[io, op1, op2, op3, op4, op5]

proc main() =
  var hdr {.noinit.}: array[6, uint8]
  while readExact(addr hdr[0], 6):
    let
      op = hdr[0]
      r = int(hdr[1])
      w = int(hdr[2]) or (int(hdr[3]) shl 8)
      h = int(hdr[4]) or (int(hdr[5]) shl 8)
    if w < 1 or w > 2048 or h < 1 or h > 2048: quit(1)
    case op
    of 1: runOp1(w, h)
    of 2: runOp2(w, h, r)
    of 3: runOp3(w, h)
    of 4: runOp4(w, h, r)
    of 5: runOp5(w, h)
    else: quit(1)

main()
