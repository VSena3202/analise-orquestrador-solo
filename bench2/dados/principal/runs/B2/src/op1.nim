## Stub: consumes the body and outputs zeros.
import frameio

proc op1*(w, h: int) =
  let inSize = (w + 1) * h
  let buf = arena(inSize)
  readRows(buf, w + 1, w + 1, h)
  zeroMem(buf, w * h)
  writeRows(buf, w, w, h)
