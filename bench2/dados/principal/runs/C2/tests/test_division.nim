## Prova exaustiva das divisões da operação 2: todo n possível, em todas as
## fronteiras de arredondamento (as funções são monótonas em S).
import ../src/division

proc expected(s, n: int): int = (2 * s + n) div (2 * n)

proc main() =
  var products: array[127 * 127 + 1, bool]
  for a in 1 .. 127:
    for b in 1 .. 127: products[a * b] = true
  template eachBoundary(n: int; body: untyped) =
    for q {.inject.} in 0 .. 255:
      let b0 = (2 * q * n - n + 1) div 2       # menor S que arredonda para q
      for s {.inject.} in [b0 - 1, b0, b0 + 1, q * n]:
        if s >= 0 and s <= 255 * n: body
  for n in 1 .. 127 * 127:
    if not products[n]: continue
    # 2^-149 vezes o inteiro: compara em float64, onde o produto é exato.
    let rec = float(cast[float32](recip(n) + (74'u32 shl 23)))
    eachBoundary(n):
      let v = float(s) * rec
      let e = expected(s, n)
      doAssert v > float(e) - 0.5 and v < float(e) + 0.5, $n & " " & $s
      doAssert v != float(e) - 0.5
  for a in 2 .. 15:
    for b in 2 .. 15:
      let n = a * b
      var mul, sh, bias = 0
      doAssert magic(n, mul, sh, bias), $n
      doAssert 255 * n + bias < 65536
      for s in 0 .. 255 * n:
        let hi = ((s + bias) * mul) shr 16
        doAssert hi shr sh == expected(s, n), $n
        doAssert (hi * (1 shl (16 - sh))) shr 16 == expected(s, n)
  for r in 1 .. 63:
    let n = (2 * r + 1) * (2 * r + 1)
    var rec, k, start: uint32
    doAssert fused(n, rec, k, start), "fused " & $r
    let rf = float(cast[float32](rec + (74'u32 shl 23)))
    let kk = float(k and 0x7fffffff'u32)
    let f0 = 8388608 + int(start and 0x7fffff'u32)
    doAssert (start shr 23) == uint32(23 + 127 - 75)
    doAssert f0 + 255 * n < 16777216
    eachBoundary(n):
      let v = float(f0 + s) * rf - kk
      doAssert abs(v - float(expected(s, n))) < 0.5, $n & " " & $s
  echo "divisoes ok"

main()
