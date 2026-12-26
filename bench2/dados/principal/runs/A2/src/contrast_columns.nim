## Passada horizontal do contraste para raios grandes.
##
## 32 linhas de mínimos e de máximos são transpostas e percorridas por colunas
## com blocos de 2r+1: sufixos do bloco anterior no próprio lugar, prefixo do
## atual em registradores. Cada saída ocupa a coluna de mínimos que acabou de ser
## usada, dispensando outro vetor de trabalho.

import simd

const
  B = 32
  Cols = 2048 + 3*127 + 8       # colunas transpostas, com margens
  Dx = Cols*B                   # dos mínimos aos máximos

func columnsSize*(w, r: int): int = 2*Dx + 64

proc suffix(t, n: int) =
  ## Extremos de cada coluna até o fim do bloco de n colunas, no lugar.
  var
    lo = ones()
    hi = zero()
    p = t + n*B
  template one(k: static int) =
    lo = minu8(lo, load(p + k*B))
    hi = maxu8(hi, load(p + k*B + Dx))
    store(p + k*B, lo)
    store(p + k*B + Dx, hi)
  while p - 8*B >= t:
    p -= 8*B
    one(7); one(6); one(5); one(4); one(3); one(2); one(1); one(0)
  let rest = (p - t) div B
  if (rest and 4) != 0:
    p -= 4*B
    one(3); one(2); one(1); one(0)
  if (rest and 2) != 0:
    p -= 2*B
    one(1); one(0)
  if (rest and 1) != 0:
    p -= B
    one(0)

proc prefix(t, win, n: int) =
  ## Saídas de n <= win colunas: sufixo em t e prefixo do bloco seguinte.
  var
    lo = ones()
    hi = zero()
    p = t
    q = t + win*B
  let e = t + n*B
  template one(k: static int) =
    store(p + k*B, sub8(maxu8(hi, load(p + k*B + Dx)), minu8(lo, load(p + k*B))))
    lo = minu8(lo, load(q + k*B))
    hi = maxu8(hi, load(q + k*B + Dx))
  while p + 8*B <= e:
    unroll8(k): one(k)
    p += 8*B
    q += 8*B
  let rest = (e - p) div B
  if (rest and 4) != 0:
    unroll4(k): one(k)
    p += 4*B
    q += 4*B
  if (rest and 2) != 0:
    one(0)
    one(1)
    p += 2*B
    q += 2*B
  if (rest and 1) != 0: one(0)

proc transposeIn(t, src, s, w: int) =
  ## Colunas 0 ..< w de 32 linhas, em grupos de quatro.
  let
    s1 = src + 4*s
    s2 = src + 8*s
    s3 = src + 12*s
    four = set32(4)
  var
    idx = stepIndex(s)
    p = t
  let e = t + w*B
  template group(o: static int) =
    block:
      let
        g0 = gather(src, idx)
        g1 = gather(s1, idx)
        g2 = gather(s2, idx)
        g3 = gather(s3, idx)
      transpose4(g0, g1, g2, g3, c0, c1, c2, c3)
      idx = add32(idx, four)
      store(p + o, c0)
      store(p + o + B, c1)
      store(p + o + 2*B, c2)
      store(p + o + 3*B, c3)
  while p + 16*B <= e:
    unroll4(k): group(4*B*k)
    p += 16*B
  while p < e:
    group(0)
    p += 4*B

proc transposeOut(dst, t, w: int, s: static int) =
  ## Devolve as 32 linhas a partir das colunas em t.
  var x = 0
  while x < w:
    let
      q = t + B*x
      q1 = q + 4*B
      q2 = q + 8*B
      q3 = q + 12*B
      o = dst + x
    unroll8(i):
      let
        idx = stepIndex(B, 4*i)
        g0 = gather(q, idx)
        g1 = gather(q1, idx)
        g2 = gather(q2, idx)
        g3 = gather(q3, idx)
      transpose4(g0, g1, g2, g3, c0, c1, c2, c3)
      store(o + 4*i*s, c0)
      store(o + (4*i + 1)*s, c1)
      store(o + (4*i + 2)*s, c2)
      store(o + (4*i + 3)*s, c3)
    x += 32

proc columns*(work, mn, dx, dst, w, r: int, ms: static int) =
  ## mn e mn+dx: extremos verticais de 32 linhas com passo ms. Grava o contraste
  ## em dst, com o mesmo passo.
  let
    win = 2*r + 1
    blocks = (w + win - 1) div win
  # A posição i corresponde à coluna i-r.
  transposeIn(work + r*B, mn, ms, w)
  transposeIn(work + r*B + Dx, mn + dx, ms, w)
  template neutral(first, last: int) =
    var i = first
    while i < last:
      store(work + i*B, ones())
      store(work + i*B + Dx, zero())
      inc i
  neutral(0, r)
  neutral(r + w, (blocks + 1)*win)
  suffix(work, win)
  for b in 0 ..< blocks:
    let t = work + b*win*B
    prefix(t, win, min(win, w - b*win))
    if b + 1 < blocks: suffix(t + win*B, win)
  transposeOut(dst, work, w, ms)
