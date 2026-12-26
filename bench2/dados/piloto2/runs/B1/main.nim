## Processador de lotes: cabecalho de 6 bytes (op, r, W le16, H le16) + corpo.
import src/[bufio, op1, op2, op3, op4, op5]

{.passL: "-static".}

proc principal() =
  var c {.noinit.}: array[6, uint8]
  while readExact(addr c, 6):
    let r = int(c[1])
    let w = int(c[2]) or (int(c[3]) shl 8)
    let h = int(c[4]) or (int(c[5]) shl 8)
    case c[0]
    of 1: op1(w, h)
    of 2: op2(w, h, r)
    of 3: op3(w, h)
    of 4: op4(w, h, r)
    of 5: op5(w, h)
    else: quit(1)

principal()
