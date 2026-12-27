## Operação 3. Com S(x,y) = soma do bloco 2x2 de canto (x,y), vale
##   |Gx| + |Gy| = 2*max(|S(x,y) - S(x-1,y-1)|, |S(x,y-1) - S(x-1,y)|).
## Colunas pares e ímpares ficam em vetores de 16 bits separados, o que evita
## conversões de largura. Borda por replicação do pixel mais próximo.
import simd, cameraio

# Só os procedimentos marcados usam AVX2; main.nim confere a CPU antes.
{.pragma: avx2, raises: [], codegenDecl: "__attribute__((target(\"avx2\"), noinline)) $# $#$#".}

const
  # Vetores de estado a distâncias constantes, para um só registrador de base.
  Lane = 1024 + 48        # palavras por vetor
  LQe = 0                 # soma horizontal de pares da última linha lida
  LQo = Lane
  LBe = 2 * Lane          # blocos 2x2 da linha anterior
  LBo0 = 3 * Lane         # os ímpares alternam entre dois lugares
  LBo1 = 4 * Lane
  LT = 5 * Lane           # blocos ímpares da linha intermediária
  StateBytes = 6 * Lane * 2

proc firstRow(s: Words, p: Bytes, w: int) {.avx2.} =
  let one = set1b(1)
  vloop(x, w):
    let e = maddubs(ld(p, x), one)
    let o = maddubs(ld(p, x + 1), one)
    sw(s +! LQe, x, e); sw(s +! LQo, x, o)
    sw(s +! LBe, x, addw(e, e)); sw(s +! LBo0, x, addw(o, o))
  s[LBo0 - 1] = 4 * uint16(p[0])

template twoRowsBody(oddPrev, oddNext: static int) =
  ## Consome as linhas y+1 e y+2 e emite y e y+1. q0 é o pixel 0 da linha y.
  let one = set1b(1)
  var order {.noinit.}: array[16, uint8]
  unroll(i, 8):
    order[2*i] = i
    order[2*i+1] = i + 8
  let zip = ldTab(order)
  template qe: Words = s +! LQe
  template qo: Words = s +! LQo
  template be: Words = s +! LBe
  template bo: Words = s +! oddPrev
  template bo2: Words = s +! oddNext
  template t: Words = s +! LT
  t[-1] = uint16(2 * (q0 + int(p1[0])))
  bo2[-1] = uint16(2 * (int(p1[0]) + int(p2[0])))
  let d2 = dst +! w
  let head = w - 1 and not 31
  template body(x: int, last: static bool) =
    let q1e = maddubs(ld(p1, x), one)
    let q1o = maddubs(ld(p1, x + 1), one)
    let e1 = addw(q1e, lw(qe, x))
    let o1 = addw(q1o, lw(qo, x))
    sw(t, x, o1)
    let q2e = maddubs(ld(p2, x), one)
    let q2o = maddubs(ld(p2, x + 1), one)
    sw(qe, x, q2e)
    sw(qo, x, q2o)
    let e2 = addw(q1e, q2e)
    let o2 = addw(q1o, q2o)
    sw(bo2, x, o2)
    let tl = lw(t, x, -1)
    let bev = lw(be, x)
    sw(be, x, e2)
    let m1e = maxsw(absw(subw(e1, lw(bo, x, -1))), absw(subw(bev, tl)))
    let m1o = maxsw(absw(subw(o1, bev)), absw(subw(e1, lw(bo, x))))
    let v1 = shufb(packusw(m1e, m1o), zip)
    let m2e = maxsw(absw(subw(e2, tl)), absw(subw(e1, lw(bo2, x, -1))))
    let m2o = maxsw(absw(subw(o2, e1)), absw(subw(o1, e2)))
    let v2 = shufb(packusw(m2e, m2o), zip)
    when last:
      # A cauda da linha y invade o começo da y+1, que já está pronto.
      let keep = ld(d2, 0)
      st(dst, x, addsb(v1, v1))
      st(d2, 0, keep)
    else: st(dst, x, addsb(v1, v1))
    st(d2, x, addsb(v2, v2))
  vloop(x, head): body(x, false)
  # Replica a coluna direita só agora, pois p1[w] pode ser o início de p2, e
  # desfaz em seguida porque a linha seguinte ainda será lida.
  let (after1, after2) = (p1[w], p2[w])
  p1[w] = p1[w - 1]
  p2[w] = p2[w - 1]
  body(head, true)
  p2[w] = after2
  p1[w] = after1

proc twoRows0(s: Words, p1, p2, dst: Bytes, w, q0: int) {.avx2.} =
  twoRowsBody(LBo0, LBo1)
proc twoRows1(s: Words, p1, p2, dst: Bytes, w, q0: int) {.avx2.} =
  twoRowsBody(LBo1, LBo0)

proc sobelFrame*(w, h: int) =
  let rows = min(h, max(2, 16384 div w) and not 1)
  let inLen = 32 + (rows + 1) * w + 64
  let outLen = (rows + 2) * w + 64
  let base = arena(inLen + outLen + StateBytes + 32)
  let raw = base +! 32
  let dst = base +! inLen
  let state = cast[Words](base +! (inLen + outLen)) +! 16
  readFull(raw, w)
  raw[w] = raw[w - 1]
  firstRow(state, raw, w)
  var q0 = int(raw[0])
  var odd = false
  var left = h - 1      # linhas ainda não lidas
  var lastRow = raw
  var pending = h       # linhas ainda não emitidas
  while pending > 0:
    let n = min(rows, left)
    if n > 0: readFull(raw, n * w)
    left -= n
    var i = 0
    var made = 0
    while pending > 0 and (i < n or left == 0):
      let p1 = if i < n: raw +! (i * w) else: lastRow
      let p2 = if i + 1 < n: raw +! ((i + 1) * w) else: p1
      if odd: twoRows1(state, p1, p2, dst +! (made * w), w, q0)
      else: twoRows0(state, p1, p2, dst +! (made * w), w, q0)
      odd = not odd
      q0 = int(p2[0])
      lastRow = p2
      i += 2
      made += min(2, pending)
      pending -= min(2, pending)
    writeFull(dst, made * w)
