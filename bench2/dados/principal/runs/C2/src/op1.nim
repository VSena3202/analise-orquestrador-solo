## Operação 1: reconstrução de linhas (filtros 0..4).
##
## As linhas ficam num anel de fendas com folga e são decodificadas no lugar.
## 0, 1 e 2 têm rotinas vetoriais próprias. 3 e 4, seriais ao longo da linha,
## são decodificados com 32 linhas em paralelo, um byte de cada por registrador:
##  * lote "solto": linhas quaisquer cuja linha superior já está pronta;
##  * lote "onda": 32 linhas consecutivas, cada uma um pixel atrás da anterior.
## Dentro dos lotes guarda-se o complemento ~x: assim piso((A+B)/2) vira uma só
## instrução de média, e o preditor 4 é invariante ao complemento.
import simd, rowio, transpose

const
  MaxSlots = 512     # linhas no anel: 512 até 1024 colunas, 256 acima disso
  Pad = 64          # folga entre linhas; a coluna -1 guarda o byte de filtro
  QCap = MaxSlots
  Refill = 48       # menor leitura parcial do anel

type State = object
  base, stride, W: int
  slots: int         # potência de 2
  filt, done: array[MaxSlots, uint8]
  q: array[3..4, array[QCap, int32]]
  qn: array[3..4, int]
  nread: int         # linhas já lidas
  ptrs, ups: array[32, int]
  dead: int          # linha morta para posições vagas

var s {.noinit.}: State
var zeroBuf: array[2048 + 128, uint8]
template zeroRow(): int = adr(zeroBuf) + 64

template slot(y: int): int = s.base + (y and (s.slots - 1)) * s.stride
template above(y: int): int = (if y == 0: zeroRow else: slot(y - 1))

proc paeth(a, b, c, zero: V): V {.inline.} =
  ## lo se o preditor A+B-C cai mais perto de min(A,B), hi se de max, senão C.
  let
    lo = min8(a, b)
    hi = max8(a, b)
    u = subs8(hi, c)
    v = subs8(c, lo)
    notHi = subs8(adds8(v, v), u)
    notLo = subs8(adds8(u, u), v)
  blendv(blendv(c, hi, eq8(notHi, zero)), lo, eq8(notLo, zero))

# Variável, e não constante: como constante o GCC troca o produto por
# deslocamento e soma, uma instrução a mais.
var pairSum: int16

proc decodeSub(p, W: int) =
  const Z = 128'u8
  let
    k = set16(pairSum)               # [b0, b1] -> [b0, b0+b1]
    dup1 = rep16([Z, Z, 1, 1, Z, Z, 5, 5, Z, Z, 9, 9, Z, Z, 13, 13])
    dup3 = rep16([Z, Z, Z, Z, 3, 3, 3, 3, Z, Z, Z, Z, 11, 11, 11, 11])
    dup7 = rep16([Z, Z, Z, Z, Z, Z, Z, Z, 7, 7, 7, 7, 7, 7, 7, 7])
    last = rep16([15'u8,15,15,15,15,15,15,15,15,15,15,15,15,15,15,15])
  var carry = zeroV()
  var x = p
  let e = p + W
  while x < e:
    var t = mullo16(ld(x), k)
    t = add8(t, shuf8(t, dup1))
    t = add8(t, shuf8(t, dup3))
    t = add8(t, shuf8(t, dup7))
    let l = shuf8(t, last)
    t = add8(add8(t, perm128(l, l, 0x08)), carry)
    st(x, t)
    carry = set1b(cast[cchar](p8(x + 31)))
    x += 32

proc decodeUp(p, up, W: int) =
  var i = 0
  while i + 64 <= W:
    st(p + i, add8(ld(p + i), ld(up + i)))
    st(p + i + 32, add8(ld(p + i + 32), ld(up + i + 32)))
    i += 64
  while i < W:
    st(p + i, add8(ld(p + i), ld(up + i)))
    i += 32

proc decodeScalar(p, up, W: int; f: uint8) =
  var a, c = 0
  if f == 3:
    for x in 0 ..< W:
      a = (int(p8(p + x)) + ((a + int(p8(up + x))) shr 1)) and 255
      p8(p + x) = uint8(a)
  else:
    for x in 0 ..< W:
      let b = int(p8(up + x))
      let pa = abs(b - c)
      let pb = abs(a - c)
      let pc = abs(a + b - 2 * c)
      let pr = if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
      a = (int(p8(p + x)) + pr) and 255
      p8(p + x) = uint8(a)
      c = b

const Chunk = 1024                  # colunas transpostas por vez

template fourSteps(blocks: int; flip: static bool; body: untyped) =
  ## Quatro colunas por volta: segunda metade da entrada, predição e primeira
  ## metade da saída ficam em registradores. body(i, residuo): V devolve a saída,
  ## complementada se flip.
  template at(j: int): int = blocks + 32 * j
  template keep(j: int; v: V) =
    let `r j` {.inject.} = v
  quad32(at, keep)
  let o0 = body(0, r0)
  let o1 = body(1, r1)
  let o2 = body(2, r2)
  let o3 = body(3, r3)
  template put(j: int; v: V) =
    when flip: st(blocks + 32 * j, vxor(ones, v))
    else: st(blocks + 32 * j, v)
  quad8(o0, o1, o2, o3, put)

proc loose[hasAvg, hasPaeth: static bool](W: int; mask3: V) {.noinline.} =
  ## 32 linhas independentes: resíduos em s.ptrs, linhas superiores em s.ups.
  let ones = set8(255)
  let zero = zeroV()
  const flip = hasAvg              # só com o preditor 4 o complemento não paga
  let res = scratch()
  let sup = res + 32 * Chunk
  var a = if flip: ones else: zero
  var c = a
  var x0 = 0
  while x0 < W:
    let x1 = min(x0 + Chunk, (W + 15) and not 15)
    gatherHalf(addr s.ptrs, x0, x1, res)
    gatherHalf(addr s.ups, x0, x1, sup)
    var p = res
    let e = res + 32 * (x1 - x0)
    while p < e:
      template atB(j: int): int = p + 32 * Chunk + 32 * j
      template keepB(j: int; v: V) =
        let `b j` {.inject.} = v
      quad32(atB, keepB)
      template step(i: int; r: V): V =
        let bb = (when i == 0: b0 elif i == 1: b1 elif i == 2: b2 else: b3)
        let b = when flip: vxor(ones, bb) else: bb
        when hasAvg and hasPaeth: a = blendv(paeth(a, b, c, zero), avg8(a, b), mask3)
        elif hasAvg: a = avg8(a, b)
        else: a = paeth(a, b, c, zero)
        a = when flip: sub8(a, r) else: add8(a, r)
        when hasPaeth: c = b
        a
      fourSteps(p, flip, step)
      p += 128
    scatterHalf(res, addr s.ptrs, x0, x1)
    x0 = x1

proc chain(W: int; m3, link, nA: V) {.noinline.} =
  ## 32 linhas pendentes quaisquer, a posição i atrasada i colunas: quem tem a
  ## linha superior na posição anterior (link) a recebe do próprio registrador.
  ## s.ptrs e s.ups já vêm com o recuo.
  let ones = set8(255)
  let zero = zeroV()
  let res = scratch()
  let sup = res + 32 * Chunk
  var a = ones
  var c = ones
  var x0 = 0
  let w = (W + 31 + 15) and not 15
  while x0 < w:
    let x1 = min(x0 + Chunk, w)
    gatherHalf(addr s.ptrs, x0, x1, res)
    gatherHalf(addr s.ups, x0, x1, sup)
    var p = res
    let e = res + 32 * (x1 - x0)
    while p < e:
      template atB(j: int): int = p + 32 * Chunk + 32 * j
      template keepB(j: int; v: V) =
        let `b j` {.inject.} = v
      quad32(atB, keepB)
      template step(i: int; r: V): V =
        let ext = vxor(ones, (when i == 0: b0 elif i == 1: b1 elif i == 2: b2 else: b3))
        let b = blendv(ext, alignr(a, perm128(a, a, 0x08), 15), link)
        a = sub8(blendv(paeth(vor(a, nA), b, vor(c, nA), zero), avg8(a, b), m3), r)
        c = b
        a
      fourSteps(p, true, step)
      p += 128
    scatterHalf(res, addr s.ptrs, x0, x1)
    x0 = x1

proc wave[hasAvg, hasPaeth, hasMask: static bool](
    W, up: int; m3, nA, nB, nC: V) {.noinline.} =
  ## 32 linhas consecutivas: a posição i está i colunas atrás da posição 0
  ## (s.ptrs já vem com esse recuo).
  let ones = set8(255)
  let zero = zeroV()
  const flip = hasAvg or hasMask
  let res = scratch()
  var a = if flip: ones else: zero
  var c = a
  var x0 = 0
  let w = (W + 31 + 15) and not 15
  while x0 < w:
    let x1 = min(x0 + Chunk, w)
    gatherHalf(addr s.ptrs, x0, x1, res)
    var p = res
    var u = up + x0 - 31
    let e = res + 32 * (x1 - x0)
    while p < e:
      template step(i: int; r: V): V =
        let above = when flip: vxor(ones, ld(u + i)) else: ld(u + i)
        let b = alignr(a, perm128(above, a, 0x21), 15)
        when hasMask:
          let am = vor(a, nA)
          let bm = vor(b, nB)
          when hasAvg:
            let av = avg8(a, b)
          when hasPaeth: a = paeth(am, bm, vor(c, nC), zero)
          else: a = min8(am, bm)
          when hasAvg: a = blendv(a, av, m3)
        elif hasAvg and hasPaeth: a = blendv(paeth(a, b, c, zero), avg8(a, b), m3)
        elif hasAvg: a = avg8(a, b)
        else: a = paeth(a, b, c, zero)
        a = when flip: sub8(a, r) else: add8(a, r)
        when hasPaeth: c = b
        a
      fourSteps(p, flip, step)
      p += 128
      u += 4
    scatterHalf(res, addr s.ptrs, x0, x1)
    x0 = x1

proc settle(y0: int) =
  ## A linha y0 ficou pronta: resolve sucessoras diretas até a próxima 3/4.
  var y = y0
  while true:
    s.done[y and (s.slots - 1)] = 1
    inc y
    if y >= s.nread: return
    let k = y and (s.slots - 1)
    if s.done[k] != 0: return
    let f = s.filt[k]
    if f <= 1: return            # a varredura cuida dela
    if f == 2: decodeUp(slot(y), slot(y - 1), s.W)
    else:
      s.q[int(f)][s.qn[int(f)]] = int32(y)
      inc s.qn[int(f)]
      return

proc runLoose(n3, n4: int) =
  ## Consome n3 linhas da fila 3 e n4 da fila 4 (as mais antigas primeiro).
  var ys {.noinit.}: array[32, int32]
  var m3 {.noinit.}: array[32, uint8]
  var n = 0
  for f in 3 .. 4:
    let take = if f == 3: n3 else: n4
    for i in 0 ..< take:
      let y = int(s.q[f][i])
      ys[n] = int32(y)
      s.ptrs[n] = slot(y)
      s.ups[n] = above(y)
      m3[n] = if f == 3: 255 else: 0
      inc n
    s.qn[f] -= take
    for i in 0 ..< s.qn[f]: s.q[f][i] = s.q[f][i + take]
  for i in n .. 31:
    s.ptrs[i] = s.dead
    s.ups[i] = s.dead
    m3[i] = 0
  let m = ld(adr m3)
  if n4 == 0: loose[true, false](s.W, m)
  elif n3 == 0: loose[false, true](s.W, m)
  else: loose[true, true](s.W, m)
  for i in 0 ..< n: settle(int(ys[i]))

proc finishSkewed(ys: ptr array[32, int32]; n: int) =
  ## Depois de um lote com recuo: refaz folgas e atualiza filas.
  # O excesso à direita alcança a folga esquerda da linha seguinte.
  let z = zeroV()
  for i in 0 ..< n:
    st(slot(int(ys[i])) + s.W + Pad - 32, z)
  st(s.dead - 32, z)
  var fresh {.noinit.}: array[32, bool]
  for i in 0 ..< n:
    let k = int(ys[i]) and (s.slots - 1)
    fresh[i] = s.done[k] == 0
    s.done[k] = 1
  for f in 3 .. 4:
    var k = 0
    for i in 0 ..< s.qn[f]:
      let y = s.q[f][i]
      if s.done[int(y) and (s.slots - 1)] == 0:
        s.q[f][k] = y
        inc k
    s.qn[f] = k
  for i in 0 ..< n:
    if fresh[i]: settle(int(ys[i]))

proc runWave(y0, n: int) =
  ## Onda sobre as linhas y0 .. y0+n-1; as já prontas passam como filtro 0.
  var m3 {.noinit.}, nA {.noinit.}, nB {.noinit.}, nC {.noinit.}: array[32, uint8]
  var ys {.noinit.}: array[32, int32]
  var seen: array[5, bool]
  for i in 0 .. 31:
    var f = 0
    if i < n:
      let k = (y0 + i) and (s.slots - 1)
      ys[i] = int32(y0 + i)
      s.ptrs[i] = slot(y0 + i) - i
      if s.done[k] == 0: f = int(s.filt[k])
      seen[f] = true
    else: s.ptrs[i] = s.dead - i
    m3[i] = if f == 3: 255 else: 0
    nA[i] = if f == 1 or f == 4: 0 else: 255
    nB[i] = if f == 2 or f == 4: 0 else: 255
    nC[i] = if f == 4: 0 else: 255
  let up = above(y0)
  template go(a, p, m: static bool) =
    wave[a, p, m](s.W, up, ld(adr m3), ld(adr nA), ld(adr nB), ld(adr nC))
  if seen[0] or seen[1] or seen[2]: go(true, true, true)
  elif not seen[4]: go(true, false, false)
  elif not seen[3]: go(false, true, false)
  else: go(true, true, false)
  finishSkewed(addr ys, n)

proc runChain(ys: ptr array[32, int32]; n: int) =
  var m3 {.noinit.}, nA {.noinit.}, link {.noinit.}: array[32, uint8]
  for i in 0 .. 31:
    m3[i] = 0
    nA[i] = 255
    link[i] = 0
    if i < n:
      let y = int(ys[i])
      let f = s.filt[y and (s.slots - 1)]
      s.ptrs[i] = slot(y) - i
      s.ups[i] = above(y) - i
      if f == 3: m3[i] = 255
      if f == 4: nA[i] = 0
      if i > 0 and ys[i - 1] == ys[i] - 1: link[i] = 255
    else:
      s.ptrs[i] = s.dead - i
      s.ups[i] = s.dead - i
  chain(s.W, ld(adr m3), ld(adr link), ld(adr nA))
  finishSkewed(ys, n)

proc runScalar() =
  let f = if s.qn[3] > 0: 3 else: 4
  let y = int(s.q[f][0])
  dec s.qn[f]
  for i in 0 ..< s.qn[f]: s.q[f][i] = s.q[f][i + 1]
  decodeScalar(slot(y), above(y), s.W, uint8(f))
  settle(y)

proc runBest(first: int; mayWait: bool): bool =
  ## Escolhe o lote de menor custo por linha pendente. Os pesos são instruções
  ## por coluna de cada lote. Devolve false se nada há a fazer ou se compensa
  ## ler mais linhas antes.
  var ys {.noinit.}: array[32, int32]
  var n = 0
  var near = 0                       # pendentes entre as 32 primeiras
  var y = first
  while y < s.nread and n < 32:
    if s.done[y and (s.slots - 1)] == 0:
      ys[n] = int32(y)
      inc n
      if y < first + 32: inc near
    inc y
  if n == 0: return false
  let n3 = min(32, s.qn[3])
  let n4 = min(32, s.qn[4])
  let both = min(32, n3 + n4)
  # Havendo o que ler, só vale rodar já um lote cheio de um único filtro.
  if mayWait and n3 < 32 and n4 < 32: return false
  var best = 45 * 64 div n
  var pick = 0
  template offer(weight, lanes, id: int) =
    if lanes > 0 and weight * 64 div lanes < best:
      best = weight * 64 div lanes
      pick = id
  offer(38, near, 1)
  offer(27, n3, 2)
  offer(33, n4, 3)
  offer(40, both, 4)
  if n3 > 0: offer(5, 1, 5)
  else: offer(14, 1, 5)
  case pick
  of 0: runChain(addr ys, n)
  of 1: runWave(first, min(32, s.nread - first))
  of 2: runLoose(n3, 0)
  of 3: runLoose(0, n4)
  of 4: runLoose(min(n3, 32 - n4), n4)
  else: runScalar()
  true

proc reconstruct*(W, H: int) =
  pairSum = 0x0101
  let stride = W + Pad
  s.slots = if W <= 1024: MaxSlots else: MaxSlots div 2
  let slots = min(H, s.slots)
  s.W = W
  s.stride = stride
  s.dead = buffer(Pad + slots * stride + 2 * Pad + stride) + Pad
  s.base = s.dead + stride + Pad
  st(s.dead - 32, zeroV())
  s.qn[3] = 0
  s.qn[4] = 0
  s.nread = 0
  var sent = 0
  var first = 0      # primeira linha ainda não pronta
  while sent < H:
    # Lê tudo o que cabe, preservando a linha anterior à primeira pendente.
    let lim = min(H, max(first - 1, 0) + s.slots)
    let y0 = s.nread
    var y = y0
    while y < lim:
      let k = y and (s.slots - 1)
      let m = min(lim - y, s.slots - k)
      readRows(slot(y) - 1, stride, W + 1, m)
      y += m
    s.nread = lim
    for y in y0 ..< lim:
      let k = y and (s.slots - 1)
      let p = slot(y)
      s.filt[k] = p8(p - 1)
      s.done[k] = 0
      st(p - 32, zeroV())
    for y in y0 ..< lim:
      let k = y and (s.slots - 1)
      if s.done[k] != 0: continue
      let f = s.filt[k]
      if f <= 1:
        if f == 1: decodeSub(slot(y), W)
        settle(y)
      elif y == y0 and (y == 0 or s.done[(y - 1) and (s.slots - 1)] != 0):
        if f == 2:
          decodeUp(slot(y), above(y), W)
          settle(y)
        else:
          s.q[int(f)][s.qn[int(f)]] = int32(y)
          inc s.qn[int(f)]
    while true:
      while first < s.nread and s.done[first and (s.slots - 1)] != 0: inc first
      let room = s.nread < H and first - 1 + s.slots - s.nread >= Refill
      if not runBest(first, room): break
    var y1 = sent
    while y1 < first:
      let m = min(first - y1, s.slots - (y1 and (s.slots - 1)))
      writeRows(slot(y1), stride, W, m)
      y1 += m
    sent = first
