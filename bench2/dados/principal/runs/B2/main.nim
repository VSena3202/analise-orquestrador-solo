{.passC: "-mavx2".}
{.passL: "-static -Wl,--gc-sections".}

import src/[frameio, op1, op2, op3, op4, op5]

proc main() =
  var hdr {.noinit.}: array[6, uint8]   # op, r, W u16le, H u16le
  while readExact(addr hdr, 6):
    let r = int(hdr[1])
    let w = int(hdr[2]) or (int(hdr[3]) shl 8)
    let h = int(hdr[4]) or (int(hdr[5]) shl 8)
    case hdr[0]
    of 1: op1(w, h)
    of 2: op2(w, h, r)
    of 3: op3(w, h)
    of 4: op4(w, h, r)
    of 5: op5(w, h)
    else: quit(1)

main()
