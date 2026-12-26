## Operação 5: distância Manhattan saturada.
##
## A distância é separável. Horizontal: 32 linhas são transpostas e varridas nos
## dois sentidos, 32 pixels por instrução. Vertical: varredura para baixo e para
## cima por faixas de 32 colunas. Como o resultado satura em 255, uma linha está
## pronta assim que as 255 seguintes foram vistas; basta reter essa cauda.
import simd, bio
{.localPassC: "-mavx2".}

const
  reachRows = 255
  start = 64
  stride = maxSide               ## constante: endereços viram deslocamentos
  cap = (arenaSize - start) div stride - 32
    ## linhas retidas; sobram 32 para o último grupo, talvez incompleto

var cols: array[maxSide, V]

proc sweepRows(base: pointer, w: int) =
  ## Distância dentro da linha, para 32 linhas no lugar.
  let one = set8(1)
  let none = set8(-1)
  let nil0 = zero()
  let blocks = (w + 15) div 16
  var
    acc = none
    p = base
    col = cast[pointer](addr cols[0])
  for b in 1 .. blocks:
    var c {.noinit.}: array[16, V]
    template row(k: int): V = pairLoad(at(p, k * stride), 16 * stride)
    transpose16(row, c)
    unroll(i, 16):
      acc = andNot(eq8(c[i], nil0), adds8(acc, one))
      store(at(col, i * 32), acc)
    p = at(p, 16)
    col = at(col, 16 * 32)
  for x in w ..< blocks * 16: store(addr cols[x], none)  # fora da imagem
  acc = none
  for b in 1 .. blocks:
    p = at(p, -16)
    col = at(col, -16 * 32)
    var v {.noinit.}, o {.noinit.}: array[16, V]
    unroll(i, 16):
      acc = min8(adds8(acc, one), load(at(col, (15 - i) * 32)))
      v[15 - i] = acc
    template fresh(k: int): V = v[k]
    transpose16(fresh, o)
    unroll(i, 16): pairStore(at(p, i * stride), 16 * stride, o[i])

proc sweepStrip[step: static int](p: pointer, rows: int, acc0: V) =
  ## Propaga +1 por linha ao longo de uma faixa de 32 colunas.
  let one = set8(1)
  var acc = acc0
  var q = p
  template visit(a: pointer) =
    acc = min8(adds8(acc, one), load(a))
    store(a, acc)
  for i in 1 .. rows div 16:
    unroll(k, 16): visit(at(q, k * step))
    q = at(q, 16 * step)
  for i in 1 .. rows mod 16:
    visit(q)
    q = at(q, step)

proc distance*(w, h: int) =
  flushOut()
  let base = addr arena[start]
  template row(y: int): pointer = at(base, y * stride)
  var kept, got = 0
  while true:
    var m = min(h - got, cap - kept)
    let final = got + m == h
    if not final: m = m and not 31
    readRows(row(kept), stride, w, m)
    got += m
    var g = 0
    while g < m:
      # O último grupo recua e refaz linhas: zeros seguem zeros, é idempotente.
      sweepRows(row(kept + (if g + 32 > m and m >= 32: m - 32 else: g)), w)
      g += 32
    let all = kept + m
    var x = 0
    while x < w:                 # x + 32 <= stride: a sobra cai no preenchimento
      let above = if kept > 0: load(at(row(kept - 1), x)) else: set8(-1)
      sweepStrip[stride](at(row(kept), x), m, above)
      sweepStrip[-stride](at(row(all - 1), x), all, set8(-1))
      x += 32
    let ready = if final: all else: all - reachRows
    writeRows(base, stride, w, ready)
    if final: break
    kept = reachRows
    moveMem(base, row(ready), kept * stride)
