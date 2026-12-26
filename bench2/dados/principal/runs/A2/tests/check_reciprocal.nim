## Verificação exaustiva da divisão de src/smooth.nim: para toda contagem N
## possível e todo quociente k, testa as somas vizinhas da fronteira k+1/2.
## nim c -r --hints:off --out:/tmp/check_reciprocal tests/check_reciprocal.nim
import std/math
import ../src/smooth

proc mean(s: int, m: float32): int =
  # O produto é exato em float64, logo há um único arredondamento para float32,
  # como em fmadd e em mul. A conversão final arredonda empates para o par.
  let p = float64(float32(float64(s) * float64(m)))
  let f = floor(p)
  let d = p - f
  result = int(f)
  if d > 0.5 or (d == 0.5 and (result and 1) == 1): inc result

var seen: array[127*127 + 1, bool]
var tested = 0
for a in 1 .. 127:
  for b in a .. 127:
    let n = a*b
    if seen[n]: continue
    seen[n] = true
    let m = reciprocal(n)
    for k in 0 .. 255:
      let edge = (2*k*n + n + 1) div 2      # menor soma que arredonda a k+1
      for s in [k*n, edge - 1, edge, k*n + n - 1]:
        if s <= 255*n:
          inc tested
          doAssert mean(s, m) == (2*s + n) div (2*n), $(n, k, s)
echo "ok: ", tested, " somas"

import ../src/smooth_narrow
tested = 0
for a in 1 .. 15:
  for b in a .. 15:
    let n = a*b
    if n < 3: continue
    let d = divider(n)
    doAssert d.m in 1 .. 65535 and d.shift in 1 .. 7, $n
    for s in 0 .. 255*n:
      inc tested
      doAssert s + d.bias < 65536
      doAssert ((s + d.bias)*d.m) shr 16 shr d.shift == (2*s + n) div (2*n), $(n, s)
echo "ok: ", tested, " somas em 16 bits"
