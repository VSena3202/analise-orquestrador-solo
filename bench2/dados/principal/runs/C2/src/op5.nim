## Operação 5: distância Manhattan ao zero mais próximo, saturada em 255.
##
## Invariante: a linha y do anel guarda a distância às fontes das linhas já
## lidas e é 1-lipschitziana em x. Logo, ao descer, D(y) = min(D(y-1)+1, H(y)),
## e só as fontes da própria linha exigem propagação horizontal; ao subir,
## D(y) = min(D(y), D(y+1)+1) basta, e pode parar na primeira linha inalterada.
## Fonte a 255 ou mais linhas não altera a saída saturada: o anel tem 254 linhas
## de espera mais um lote.
import simd, rowio

{.localPassC: "-fno-ivopts -fno-tree-slsr".}   # ver notas em op2 e op4

const
  Batch = 64
  Slots = 254 + Batch
  Pad = 64
  TmpPad = 160

var cone: array[320, uint8]           # 0, 1, 2 ... saturado em 255
var late: array[2048, int32]           # fontes cujo cone segue para a direita

proc extendRight(d, W, x0: int) =
  ## Continuação de um cone além de 32 pixels, enquanto melhorar a linha.
  var x = x0 + 32
  var k = 32
  while x < W and k < 256 and int(p8(d + x)) > k:
    st(d + x, min8(ld(d + x), ld(adr(cone) + k)))
    x += 32
    k += 32

proc extendLeft(d, x0: int; rev: V) =
  var x = x0 - 33
  var k = 33
  while x >= 0 and k < 256 and int(p8(d + x)) > k:
    let v = shuf8(ld(adr(cone) + k), rev)
    st(d + x - 31, min8(ld(d + x - 31), perm128(v, v, 1)))   # x-31 >= -31: folga
    x -= 32
    k += 32

proc seedRow[stamp: static bool](d, prev, W, dst: int): int {.noinline.} =
  ## dst = min(D(y-1)+1, 0 nas fontes). Com stamp (e dst = d) também aplica o
  ## cone |dx| de cada fonte e devolve quantas são. As fontes de um par de
  ## blocos são tratadas depois de calculado o par seguinte, que o cone alcança.
  let one = set8(1)
  let zero = set8(int(cone[0]))        # opaco: evita refazer o zero a cada volta
  let rev = rep16([15'u8, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0])
  let right = ld(adr cone)
  let l = shuf8(ld(adr(cone) + 1), rev)
  let left = perm128(l, l, 1)
  let toPrev = prev - d
  let toDst = dst - d
  var before = zero
  var p = d
  let e = d + W
  var n = 0
  var nLate = 0

  proc visit(q0, d, W: int; left, right, zero, rev: V; n, nLate: var int) {.noinline.} =
    # Só as fontes valem zero em D.
    var m = uint64(movmsk(eq8(ld(q0), zero))) or
            uint64(movmsk(eq8(ld(q0 + 32), zero))) shl 32
    n += int(popcnt64(m))
    while m != 0:
      let q = q0 + int(ctz64(m))
      st(q - 32, min8(left, ld(q - 32)))
      st(q, min8(right, ld(q)))
      if p8(q + 32) > 32:
        late[nLate] = int32(q - d)
        inc nLate
      if p8(q - 33) > 33: extendLeft(d, q - d, rev)
      m = m and (m - 1)

  template half(o: int): V =
    let z = eq8(ld(p + o), zero)
    let t = vandn(z, adds8(one, ld(p + toPrev + o)))
    when stamp: st(p + o, t)
    else: st(p + toDst + o, t)
    z
  template check(z: V; q: int) =
    if testz(z, z) == 0: visit(q, d, W, left, right, zero, rev, n, nLate)
  when stamp:
    # Dois pares por volta, para não copiar o acumulador de um para o outro.
    let e4 = e - 96
    while p < e4:
      let u0 = half(0)
      let u1 = half(32)
      let u = vor(u0, u1)
      check(before, p - 64)
      let w0 = half(64)
      let w1 = half(96)
      before = vor(w0, w1)
      check(u, p)
      p += 128
  let e2 = e - 32
  while p < e2:
    let z0 = half(0)
    let z1 = half(32)
    when stamp:
      check(before, p - 64)
      before = vor(z0, z1)
    p += 64
  if p < e:
    let z0 = half(0)
    when stamp:
      check(before, p - 64)
      before = z0
      # O segundo bloco do par é só folga, nunca zero.
      p += 64
  when stamp:
    if testz(before, before) == 0: visit(p - 64, d, W, left, right, zero, rev, n, nLate)
    for i in 0 ..< nLate: extendRight(d, W, int(late[i]))
  n

proc spread[check: static bool](src, dst, W, s: int; tail: V): int {.noinline.} =
  ## dst(x) = min(src(x), src(x±s)+s). Com check, devolve 0 se toda a linha
  ## ficou <= 2s, caso em que passadas maiores nada mudariam.
  let step = set8(s)
  let toDst = dst - src
  let back = -s
  var m = zeroV()
  var p = src
  let e = src + W - 32
  template one(): V = min8(adds8(step, min8(ld(p + back), ld(p + s))), ld(p))
  while p < e:
    let v = one()
    st(p + toDst, v)
    when check: m = max8(m, v)
    p += 32
  let v = one()
  st(p + toDst, v)
  when check:
    m = subs8(max8(m, vand(v, tail)), set8(min(255, 2 * s)))
    result = int(testz(m, m) == 0)

proc lift(d, below, W: int) {.noinline.} =
  let one = set8(1)
  let off = below - d
  var p = d
  let e = d + W
  while p < e:
    st(p, min8(adds8(one, ld(p + off)), ld(p)))
    p += 32

proc liftCheck(d, below, W: int): bool {.noinline.} =
  ## Igual a lift; informa se algo mudou.
  let one = set8(1)
  let off = below - d
  var diff = zeroV()
  var p = d
  let e = d + W
  while p < e:
    let old = ld(p)
    let v = min8(adds8(one, ld(p + off)), old)
    st(p, v)
    diff = vor(diff, vxor(v, old))
    p += 32
  testz(diff, diff) == 0

proc copyRow(dst, src, W: int) =
  for x in countup(0, W - 1, 32): st(dst + x, ld(src + x))

proc zeros(d, W: int): int =
  for x in countup(0, W - 1, 32): result += int(popcnt64(uint64(movmsk(eq8(ld(d + x), zeroV())))))

proc distance*(W, H: int) =
  let slots = min(H, Slots)
  let stride = W + Pad
  let base = buffer(slots * stride + 2 * Pad) + Pad
  let full = set8(255)
  for i in 0 ..< cone.len: cone[i] = uint8(min(i, 255))
  # Folgas nunca parecem fontes e as bordas do rascunho não propagam nada.
  for i in 0 ..< slots: fill(base + i * stride + W, Pad, full)
  let tmpA = scratch() + TmpPad
  let tmpB = tmpA + 2048 + 2 * TmpPad
  fill(tmpA - TmpPad, 2 * (2048 + 2 * TmpPad), full)
  fill(scratch() + 2 * (2048 + 2 * TmpPad), 2048 + 64, full)
  var prev = scratch() + 2 * (2048 + 2 * TmpPad)
  var tailBytes {.noinit.}: array[32, uint8]
  let tl = (W - 1) and 31
  for i in 0 .. 31: tailBytes[i] = if i <= tl: 255 else: 0
  let tail = ld(adr tailBytes)

  template slot(y: int): int = base + (y mod slots) * stride
  var dense = false
  var level = 2                       # passadas esperadas na linha densa
  var y = 0
  var sent = 0
  while y < H:
    let m = min(Batch, H - y)
    var i = 0
    while i < m:
      let k = (y + i) mod slots
      let c = min(m - i, slots - k)
      readRows(base + k * stride, stride, W, c)
      i += c
    for yy in y ..< y + m:
      let d = slot(yy)
      if not dense: dense = seedRow[true](d, prev, W, d) * 24 > W
      else:
        discard seedRow[false](d, prev, W, tmpA)
        # De tempos em tempos reavalia o número de passadas e a densidade.
        let probe = (yy and 15) == 0
        if probe: level = 1
        var a = tmpA
        var b = tmpB
        var s = 1
        var n = 1
        while n < level:
          discard spread[false](a, b, W, s, tail)
          swap(a, b)
          s = s * 2
          inc n
        while spread[true](a, d, W, s, tail) != 0 and s < 128:
          copyRow(b, d, W)
          swap(a, b)
          s = s * 2
          inc n
        level = n
        if probe: dense = zeros(d, W) * 32 > W
      prev = d
    # Subida: obrigatória dentro do lote, depois só enquanto algo mudar.
    var u = y + m - 2
    while u >= y:
      lift(slot(u), slot(u + 1), W)
      dec u
    while u >= sent and liftCheck(slot(u), slot(u + 1), W): dec u
    y += m
    let ready = if y == H: H else: max(sent, y - 254)
    while sent < ready:
      let k = sent mod slots
      let c = min(ready - sent, slots - k)
      writeRows(base + k * stride, stride, W, c)
      sent += c
