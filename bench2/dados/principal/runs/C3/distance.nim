## Operação 5 em fluxo. Na descida, F[y] = min(F[y-1]+1, fontes de y); como
## F[y-1]+1 já varia no máximo 1 por coluna, só fontes novas precisam ser
## propagadas na horizontal. Na subida basta D[y] = min(F[y], D[y+1]+1).
## Uma linha está pronta quando nenhuma fonte ainda não lida pode melhorá-la.
import std/bitops
import simd, cameraio, vecutil

# Só os procedimentos marcados usam AVX2; main.nim confere a CPU antes.
{.pragma: avx2, raises: [], codegenDecl: "__attribute__((target(\"avx2\"), noinline)) $# $#$#".}

const
  Margin = 192
  Budget = 336 * 1024

type Ramps = object
  up: array[320, uint8]    # 0, 1, 2, ... saturado
  down: array[320, uint8]  # espelho: down[319-i] = i

var ramps: Ramps

proc descend(p, prev: Bytes, w: int): int {.avx2.} =
  ## Converte a linha de pixels p em distâncias vindas de cima e conta fontes.
  let one = set1b(1)
  let z = zero()
  var count = z
  let keep = ld(p, w)
  st(p, w, set1b(-1))
  vloop(x, w):
    let src = eqb(z, ld(p, x))
    count = subb(count, src)
    st(p, x, vandnot(src, addsb(one, ld(prev, x))))
  st(p, w, keep)
  if testz(count, count) != 0: return 0
  var sums {.noinit.}: array[32, uint8]
  let q = cast[Bytes](addr sums)
  st(q, 0, sadb(count, z))
  let s = cast[ptr array[4, int]](q)
  s[0] + s[1] + s[2] + s[3]

proc extend(p: Bytes, c, w: int) {.avx2.} =
  ## Continua as rampas da fonte c além de 31 colunas enquanto melhorarem algo.
  let up = cast[Bytes](addr ramps.up)
  let down = cast[Bytes](addr ramps.down)
  var i = 32
  while c + i < w and int(p[c + i]) > i:
    st(p, c + i, minb(ld(up, i), ld(p, c + i)))
    i += 32
  i = 32
  while c - i >= 0 and int(p[c - i]) > i:
    st(p, c - i - 31, minb(ld(down, 288 - i), ld(p, c - i - 31)))
    i += 32

proc spreadFew(p: Bytes, w: int) {.avx2.} =
  ## Poucas fontes: cada uma aplica rampas até deixar de melhorar algo.
  let z = zero()
  let up = cast[Bytes](addr ramps.up)
  let down = cast[Bytes](addr ramps.down[288])
  let keepL = ld(p, -32)
  let keepR = ld(p, w)
  # Valor 1 fora da linha: não é fonte nem pede extensão.
  st(p, -32, set1b(1))
  st(p, w, set1b(1))
  vloop(x, w):
    var m = movemask(eqb(z, ld(p, x)))
    while m != 0:
      let c = x + countTrailingZeroBits(m)
      m = m and (m - 1)
      st(p, c, minb(ld(up, 0), ld(p, c)))
      st(p, c - 31, minb(ld(down, 0), ld(p, c - 31)))
      if p[c + 32] > 32 or p[c - 32] > 32: extend(p, c, w)
  st(p, -32, keepL)
  st(p, w, keepR)

template relaxBody(wantDiff, wantPeak: static bool) =
  let kv = set1b(cint(k))
  when wantDiff:
    var diff = zero()
  when wantPeak:
    var peak = zero()
  vloop(x, w):
    let near = addsb(kv, minb(ld(p, x - k), ld(p, x + k)))
    when wantDiff:
      let old = ld(p, x)
      let v = minb(near, old)
      diff = vor(diff, vxor(v, old))
    else:
      let v = minb(near, ld(p, x))
    st(p, x, v)
    when wantPeak: peak = maxb(peak, v)
  when wantDiff:
    if testz(diff, diff) != 0: result = true
  when wantPeak:
    # O alcance já é 2k-1; quem vale até 2k não melhora com fonte mais longe.
    let lim = set1b(cint(2 * k))
    if movemask(eqb(maxb(peak, lim), lim)) == high(cuint): result = true

proc relax(p: Bytes, w, k: int): bool {.avx2.} = relaxBody(false, false)
proc relaxPeak(p: Bytes, w, k: int): bool {.avx2.} = relaxBody(false, true)
proc relaxDiff(p: Bytes, w, k: int): bool {.avx2.} = relaxBody(true, true)

proc guard(p, saved: Bytes, w: int) {.avx2.} =
  ## Cerca a linha com 128 colunas fictícias sem fontes de cada lado.
  let ff = set1b(-1)
  unroll(i, 4):
    st(saved, 32 * i, ld(p, 32 * i - 128))
    st(p, 32 * i - 128, ff)
  unroll(i, 5):
    st(saved, 128 + 32 * i, ld(p, w + 32 * i))
    st(p, w + 32 * i, ff)

proc unguard(p, saved: Bytes, w: int) {.avx2.} =
  unroll(i, 4): st(p, 32 * i - 128, ld(saved, 32 * i))
  unroll(i, 5): st(p, w + 32 * i, ld(saved, 128 + 32 * i))

proc spreadMany(p, saved: Bytes, w, sure: int): int =
  ## Muitas fontes: passos 1, 2, 4, ... cobrem raio 1, 3, 7, ... e param cedo.
  ## Os primeiros `sure` passos dispensam o teste. Devolve o número de passos.
  guard(p, saved, w)
  while result < 8:
    let k = 1 shl result
    inc result
    if result <= sure: discard relax(p, w, k)
    elif result <= 3:
      if relaxPeak(p, w, k): break
    elif relaxDiff(p, w, k): break
  unguard(p, saved, w)

proc sweepRight(cols: Bytes, w: int) {.avx2.} =
  ## cols: pixels transpostos (32 linhas por coluna) -> distância à esquerda.
  let one = set1b(1)
  let z = zero()
  var a = set1b(-1)
  vloop(x, 32 * w):
    a = vandnot(eqb(z, ld(cols, x)), addsb(a, one))
    st(cols, x, a)

proc sweepLeft(cols: Bytes, w: int) {.avx2.} =
  let one = set1b(1)
  var a = set1b(-1) # distância + 1
  let last = cols +! (32 * (w - 1))
  vloop(x, 32 * w):
    let v = minb(a, ld(last, -x))
    st(last, -x, v)
    a = addsb(v, one)

template descendStrip(m: static int) =
  block:
    var acc {.noinit.}: array[m, V]
    var q = p +! x
    unroll(i, m): acc[i] = addsb(ld(prev, x + 32 * i), one)
    for _ in 0 ..< 32:
      unroll(i, m):
        block:
          let v = minb(acc[i], ld(q, 32 * i))
          st(q, 32 * i, v)
          acc[i] = addsb(v, one)
      q = q +! w
    x += 32 * m

proc descendBlock(p, prev: Bytes, w: int) {.avx2.} =
  ## Combina 32 linhas de distâncias horizontais com a linha de cima.
  let one = set1b(1)
  let keep = ld(p, 32 * w)
  var x = 0
  while x + 224 < w: descendStrip(8)
  while x + 96 < w: descendStrip(4)
  while x < w: descendStrip(1)
  st(p, 32 * w, keep)

proc transposedBlock(p, prev, cols: Bytes, w: int) =
  ## 32 linhas de uma vez, a custo fixo: varre na horizontal com as linhas
  ## transpostas e só depois desce.
  var rows {.noinit.}: array[32, int]
  for i in 0 ..< 32: rows[i] = cast[int](p) + i * w
  let lanes = cast[Lanes](addr rows)
  template tiles(op: untyped) =
    # O último ladrilho recua para terminar na borda.
    block:
      var t {.inject.} = 0
      while t < w - 16:
        op
        t += 16
      t = w - 16
      op
  tiles: gather(lanes, t, cols +! (32 * t))
  sweepRight(cols, w)
  sweepLeft(cols, w)
  tiles: scatter(cols +! (32 * t), lanes, t)
  descendBlock(p, prev, w)

template climbStrip(m: static int) =
  ## Faixa de m vetores: linhas novas sem teste; nas antigas, já relaxadas,
  ## para na primeira que não muda.
  block:
    var acc {.noinit.}: array[m, V]
    var q = base +! (last * w + x)
    let mid = base +! (fresh * w + x)
    let first = base +! x
    unroll(i, m): acc[i] = addsb(ld(q, 32 * i), one)
    while cast[int](q) > cast[int](mid):
      q = q +! (-w)
      unroll(i, m):
        block:
          let v = minb(acc[i], ld(q, 32 * i))
          st(q, 32 * i, v)
          acc[i] = addsb(v, one)
    while cast[int](q) > cast[int](first):
      q = q +! (-w)
      var diff = zero()
      unroll(i, m):
        block:
          let old = ld(q, 32 * i)
          let v = minb(acc[i], old)
          diff = vor(diff, vxor(v, old))
          st(q, 32 * i, v)
          acc[i] = addsb(v, one)
      if testz(diff, diff) != 0: break
    x += 32 * m

proc climb(base: Bytes, w, fresh, last: int) {.avx2.} =
  ## Faixas da esquerda para a direita: a cauda de uma linha cai no início da
  ## seguinte, já final, e ali a operação não altera nada.
  let one = set1b(1)
  st(base +! ((last + 1) * w), 0, set1b(-1))
  var x = 0
  while x + 224 < w: climbStrip(8)
  if x + 96 < w: climbStrip(4)
  if x + 32 < w: climbStrip(2)
  while x < w: climbStrip(1)

proc rowPeak(p: Bytes, w: int): int {.avx2.} =
  var m = zero()
  var x = 0
  while x + 32 <= w:
    m = maxb(m, ld(p, x))
    x += 32
  m = maxb(m, ld(p, w - 32))
  var t {.noinit.}: array[32, uint8]
  st(cast[Bytes](addr t), 0, m)
  for v in t: result = max(result, int(v))

proc distanceFrame*(w, h: int) =
  if ramps.up[1] == 0:
    for i in 0 ..< 320:
      ramps.up[i] = uint8(min(i, 255))
      ramps.down[319 - i] = uint8(min(i, 255))
  # Uma fonte a 255 linhas ou mais já satura: 255 linhas de espera bastam.
  let cap = min(h, max(Budget div w, 336))
  let mem = arena(Margin + cap * w + Margin + w + 64 + 288 + 32 * w)
  let base = mem +! Margin
  let far = base +! (cap * w + Margin) # linha fictícia sem fontes acima
  let saved = far +! (w + 64)
  let cols = saved +! 288
  fillVec(far, 255, w + 32)
  var sure = 0    # passos horizontais que a linha anterior precisou, menos um
  var costly = 0  # linhas caras em sequência
  var held = 0   # linhas já processadas que continuam no buffer
  var left = h
  while true:
    let n = min(left, cap - held)
    readFull(base +! (held * w), n * w)
    left -= n
    var y = held
    while y < held + n:
      let p = base +! (y * w)
      let prev = if y > 0: p +! (-w) else: far
      let sources = descend(p, prev, w)
      var cost = 0 # instruções por vetor, aproximadas
      if sources > 0:
        if sources * 32 <= w:
          spreadFew(p, w)
          cost = 4 + sources * 860 div w
        else:
          let steps = spreadMany(p, saved, w, sure)
          sure = max(steps - 2, 0)
          cost = 2 + 6 * steps
      inc y
      # Duas linhas seguidas caras: o próximo bloco sai pelo caminho fixo.
      if cost > 27:
        inc costly
        if costly >= 2 and y + 32 <= held + n:
          transposedBlock(base +! (y * w), p, cols, w)
          y += 32
      else: costly = 0
    let rows = held + n
    climb(base, w, max(held - 1, 0), rows - 1)
    if left == 0:
      writeFull(base, rows * w)
      break
    # A próxima fonte possível está na linha `rows`. A condição é monótona:
    # se vale para uma linha, vale para as de cima.
    var lo = max(rows - 255, 0)  # linhas [0, lo) com certeza prontas
    var hi = rows - 1            # a última fica para dar início à descida
    while lo < hi:
      let mid = (lo + hi) div 2
      if rowPeak(base +! (mid * w), w) <= rows - mid: lo = mid + 1
      else: hi = mid
    writeFull(base, lo * w)
    held = rows - lo
    copyVec(base, base +! (lo * w), held * w)
