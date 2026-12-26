## Stub: consumes the body and outputs zeros.
import frameio

proc op4*(w, h, r: int) =
  let inSize = (w) * h
  let buf = arena(inSize)
  readRows(buf, w, w, h)
  zeroMem(buf, w * h)
  writeRows(buf, w, w, h)
