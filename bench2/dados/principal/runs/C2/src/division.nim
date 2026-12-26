## Constantes de divisão exata da operação 2 (verificadas em tests/test_division).
const
  Bias* = uint32(23 + 127 - 75) shl 23 ## float 2^23 · 2^-75: ulp 2^-75
  RecShift* = 74'u32 shl 23            ## recíprocos escalados por 2^-74

proc f32bits(x: float): uint32 {.inline.} = cast[uint32](float32(x))

const RecNudge* = 1.0 + 1.0001 / 16777216.0   # um pouco acima de 1 + 2^-24

proc recip*(n: int): uint32 =
  ## float32 com 0 < rec·n - 1 < 1,0001·2^-23, escalado.
  f32bits(RecNudge / float(n)) - RecShift

proc fused*(n: int; rec, k, start: var uint32): bool =
  ## Procura rec, K e t com |(2^23 + b)·rec - K - S/n| < 1/(2n) para todo S em
  ## [0, 255n], onde 2^23 + b = K·n - t. Basta checar os extremos (é linear).
  let r0 = f32bits(1.0 / float(n))
  var kk = (8388608 + n) div n + 1
  while kk * n + 1 + 255 * n < 16777216:       # S não pode mudar o expoente
    for dr in [0'i32, 1, -1]:
      let bits = uint32(int32(r0) + dr)
      let rf = float(cast[float32](bits))
      for t in [0, 1, -1]:
        let f0 = float(kk * n - t)
        let e0 = (f0 * rf - float(kk)) * float(n)
        let e1 = ((f0 + float(255 * n)) * rf - float(kk) - 255.0) * float(n)
        if abs(e0) < 0.499 and abs(e1) < 0.499:
          rec = bits - RecShift
          k = 0x80000000'u32 or uint32(kk)
          start = Bias + uint32(kk * n - t - 8388608)
          return true
    kk += max(1, 400000 div n)
  false

proc magic*(n: int; mul, sh, bias: var int): bool =
  ## (S + bias)·mul shr (16+sh) = arredondamento de S/n para S <= 255n.
  ## bias = n div 2 com multiplicador por excesso, ou n div 2 + 1 por falta.
  for k in 1 .. 8:
    let t = 1 shl (16 + k)
    let c = (t + n - 1) div n
    if c > 65535: break
    sh = k
    if (255 * n + n div 2) * (c * n - t) < t:
      mul = c
      bias = n div 2
      return true
    if 255 * (t - (c - 1) * n) <= c - 1:
      mul = c - 1
      bias = n div 2 + 1
      return true
  false
