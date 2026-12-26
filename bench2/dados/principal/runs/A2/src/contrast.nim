## Operação 4: máximo menos mínimo na janela recortada.
##
## Na vertical, raios até 3 usam a janela direta, com a parte comum calculada uma
## vez a cada duas linhas; os demais usam blocos de van Herk/Gil-Werman, com três
## comparações por extremo independentemente do raio. Na horizontal, raios
## pequenos compõem janelas crescentes por leituras deslocadas, com fatores
## escolhidos em compilação para minimizar instruções; os grandes repetem o
## esquema de blocos sobre linhas transpostas (contrast_columns). Fora da imagem
## os elementos são neutros.
##
## Os passos entre linhas são constantes para reduzir o cálculo de endereços.

import simd, io, contrast_columns

const
  Group = 16                    # linhas por passada vertical
  Batch = 32                    # linhas por passada horizontal
  MaxDirect = 3                 # maior raio da janela vertical direta
  MaxAcross = 17                # maior raio da composição horizontal
  MaxStages = 3
  S = 2048                      # passo das linhas de entrada
  Ms = S + 96                   # passo dos extremos: margens de 32 e 64 bytes
  Dx = Batch*Ms                 # dos mínimos aos máximos
  Ts = S + 160                  # tamanho de cada linha de trabalho horizontal

type Plan = object
  n: int
  f: array[MaxStages, int]

func bestPlan(target: int): Plan {.compileTime.} =
  ## Menor soma de (fator+1) cujo produto cobre a janela.
  var best = high(int)
  var res: Plan
  proc go(cover, cost, depth: int, cur: Plan) =
    if cover >= target:
      if cost < best:
        best = cost
        res = cur
      return
    if depth == MaxStages: return
    for f in 2 .. 5:
      var nx = cur
      nx.f[depth] = f
      nx.n = depth + 1
      go(cover * f, cost + f + 1, depth + 1, nx)
  go(1, 0, 0, Plan())
  res

template strips(w: int, x, m, body: untyped) =
  ## Faixas de 128 colunas e, no resto, de 32.
  block:
    var x {.inject.} = 0
    while x + 128 <= w:
      block:
        const m {.inject.} = 4
        body
      x += 128
    while x < w:
      block:
        const m {.inject.} = 1
        body
      x += 32

proc suffix(p0, q0, n, w: int) =
  ## p[j], q[j] recebem mínimo e máximo das linhas j..n-1. As linhas brutas
  ## estão Group linhas antes de p e são sobrescritas depois de lidas.
  strips(w, x, m):
    var lo {.noinit.}, hi {.noinit.}: array[m, V]
    for k in 0 ..< m:
      lo[k] = ones()
      hi[k] = zero()
    var
      left = n
      p = p0 + x + n*S
      q = q0 + x + n*S
    template row(at: static int) =
      for k in 0 ..< m:
        const v = at*S - Group*S
        lo[k] = minu8(lo[k], load(p + v + 32*k))
        hi[k] = maxu8(hi[k], load(p + v + 32*k))
      for k in 0 ..< m:
        store(p + at*S + 32*k, lo[k])
        store(q + at*S + 32*k, hi[k])
    while left >= 4:
      row(-1); row(-2); row(-3); row(-4)
      p -= 4*S
      q -= 4*S
      left -= 4
    while left > 0:
      row(-1)
      p -= S
      q -= S
      dec left

proc forward(p0, q0, raw0, st, mn, n, nraw, w: int, fresh, last: bool,
             still: static bool) =
  ## Combina o sufixo do bloco (p, q) com o prefixo acumulado do seguinte, cujas
  ## linhas novas estão em raw. `still`: o sufixo é o mesmo em todas as linhas
  ## (topo da imagem). `fresh` e `last` indicam começo e fim do prefixo, que
  ## entre chamadas fica em st.
  strips(w, x, m):
    var lo {.noinit.}, hi {.noinit.}: array[m, V]
    for k in 0 ..< m:
      lo[k] = if fresh: ones() else: load(st + x + 32*k)
      hi[k] = if fresh: zero() else: load(st + S + x + 32*k)
    var
      left = nraw
      p = p0 + x
      q = q0 + x
      raw = raw0 + x
      a = mn + x
    template source(): int = (when still: raw else: p - Group*S)
    template emit(at: static int) =
      const g = when still: 0 else: at
      for k in 0 ..< m:
        store(a + at*Ms + 32*k, minu8(lo[k], load(p + g*S + 32*k)))
        store(a + Dx + at*Ms + 32*k, maxu8(hi[k], load(q + g*S + 32*k)))
    template advance(at: static int) =
      for k in 0 ..< m:
        lo[k] = minu8(lo[k], load(source() + at*S + 32*k))
        hi[k] = maxu8(hi[k], load(source() + at*S + 32*k))
    template next(rows: static int) =
      when still: raw += rows*S
      else:
        p += rows*S
        q += rows*S
      a += rows*Ms
    while left >= 4:
      unroll4(i):
        emit(i)
        advance(i)
      next(4)
      left -= 4
    while left > 0:
      emit(0)
      advance(0)
      next(1)
      dec left
    left = n - nraw
    while left > 0:
      emit(0)
      next(1)
      dec left
    if not last:
      for k in 0 ..< m:
        store(st + x + 32*k, lo[k])
        store(st + S + x + 32*k, hi[k])

proc direct(src, mn, n, w: int, r: static int) =
  ## Extremos verticais de n linhas; src aponta r linhas acima da primeira. As
  ## janelas de duas linhas seguidas têm 2r linhas em comum.
  var i = 0
  while i < n:
    var
      p = src + i*S
      q = mn + i*Ms
    let e = p + w
    template one(o: static int) =
      block:
        template extreme(op: untyped, at: static int) =
          var v = op(load(p + S + o), load(p + 2*S + o))
          when r > 1:
            v = op(v, load(p + 3*S + o))
            v = op(v, load(p + 4*S + o))
          when r > 2:
            v = op(v, load(p + 5*S + o))
            v = op(v, load(p + 6*S + o))
          store(q + at + o, op(v, load(p + o)))
          store(q + at + Ms + o, op(v, load(p + (2*r + 1)*S + o)))
        block: extreme(minu8, 0)
        block: extreme(maxu8, Dx)
    while p + 128 <= e:
      unroll4(k): one(32*k)
      p += 128
      q += 128
    while p < e:
      one(0)
      p += 32
      q += 32
    i += 2

template extremum(op: untyped, p, cur, last, f: static int, base: int): V =
  ## Extremo de f janelas de `cur` elementos que cobrem `last + cur`.
  var v = load(base + p)
  when f > 2: v = op(v, load(base + p + cur))
  when f > 3: v = op(v, load(base + p + 2*cur))
  when f > 4: v = op(v, load(base + p + 3*cur))
  op(v, load(base + p + last))

proc stage(src, dst, w: int, r, k, cur: static int) {.inline.} =
  ## Etapa k da composição: janelas de `cur` elementos a partir de src passam às
  ## do plano. A última grava em dst a diferença entre os extremos.
  const
    win = 2*r + 1
    plan = bestPlan(win)
    f = plan.f[k]
    last = min(cur*f, win) - cur
    final = k == plan.n - 1
    upper = when k == 0: Dx else: Ts
  var
    a = src
    b = dst
  let e = src + w + win - cur - last
  template one(o: static int) =
    block:
      let
        lo = extremum(minu8, o, cur, last, f, a)
        hi = extremum(maxu8, o + upper, cur, last, f, a)
      when final: store(b + o, sub8(hi, lo))
      else:
        store(b + o, lo)
        store(b + o + Ts, hi)
  while a + 128 <= e:
    unroll4(u): one(32*u)
    a += 128
    b += 128
  while a < e:
    one(0)
    a += 32
    b += 32

proc across(dst, mn, work, n, w: int, r: static int) =
  ## Contraste de n linhas a partir dos extremos verticais, por composição de
  ## janelas. As margens esquerdas já são neutras.
  const
    plan = bestPlan(2*r + 1)
    c1 = plan.f[0]
    c2 = c1*plan.f[1]
  for i in 0 ..< n:
    let
      a = mn + i*Ms
      d = dst + i*w
    store(a + w, ones())
    store(a + Dx + w, zero())
    when plan.n == 1: stage(a - r, d, w, r, 0, 1)
    else:
      stage(a - r, work, w, r, 0, 1)
      when plan.n == 2: stage(work, d, w, r, 1, c1)
      else:
        stage(work, work, w, r, 1, c1)
        stage(work, d, w, r, 2, c2)

proc blank(w, h: int) =
  ## Janela de um pixel: contraste nulo.
  let base = arena(Batch*w)
  var y = 0
  while y < h:
    readExact(base, min(Batch, h - y)*w)
    y += Batch
  fill(base, Batch*w, 0)
  y = 0
  while y < h:
    writeExact(base, min(Batch, h - y)*w)
    y += Batch

proc finish(mn, work, n, w, r: int) =
  ## Passada horizontal e escrita de n linhas.
  if r > MaxAcross:
    # A área dos mínimos já foi consumida quando as saídas são gravadas.
    columns(work, mn, Dx, mn, w, r, Ms)
    writeRows(mn, Ms, w, n)
    # As margens não são alteradas por linhas de até 2048 colunas.
  else:
    let dst = work + 2*Ts
    case r
    of 1: across(dst, mn, work, n, w, 1)
    of 2: across(dst, mn, work, n, w, 2)
    of 3: across(dst, mn, work, n, w, 3)
    of 4: across(dst, mn, work, n, w, 4)
    of 5: across(dst, mn, work, n, w, 5)
    of 6: across(dst, mn, work, n, w, 6)
    of 7: across(dst, mn, work, n, w, 7)
    of 8: across(dst, mn, work, n, w, 8)
    of 9: across(dst, mn, work, n, w, 9)
    of 10: across(dst, mn, work, n, w, 10)
    of 11: across(dst, mn, work, n, w, 11)
    of 12: across(dst, mn, work, n, w, 12)
    of 13: across(dst, mn, work, n, w, 13)
    of 14: across(dst, mn, work, n, w, 14)
    of 15: across(dst, mn, work, n, w, 15)
    of 16: across(dst, mn, work, n, w, 16)
    else: across(dst, mn, work, n, w, 17)
    writeExact(dst, n*w)

proc workspace(rows, w, r: int): tuple[base, mn, work: int] =
  let extra = if r > MaxAcross: columnsSize(w, r) else: 2*Ts + Batch*w + 32
  result.base = arena(rows*S + 32 + 2*Dx + extra)
  result.mn = result.base + rows*S + 32
  result.work = result.mn - 32 + 2*Dx
  for i in 0 ..< Batch:
    store(result.mn + i*Ms - 32, ones())
    store(result.mn + Dx + i*Ms - 32, zero())

proc contrastDirect(w, h, r: int) =
  let
    (base, mn, work) = workspace(Batch + 2*r + 1, w, r)
    fresh = base + 2*r*S
  # Repetir a primeira e a última linha não altera os extremos da janela.
  var got = min(r, h)
  readRows(fresh - r*S, S, w, got)
  for i in 1 .. r: copyRow(fresh - (r + i)*S, fresh - r*S, w)
  for i in got ..< r: copyRow(fresh - (r - i)*S, fresh - (r - got + 1)*S, w)
  var y = 0
  while y < h:
    let
      n = min(Batch, h - y)
      m = max(0, min(n, h - got))
    readRows(fresh, S, w, m)
    for i in m ..< n: copyRow(fresh + i*S, fresh + (m - 1)*S, w)
    got += m
    case r
    of 1: direct(base, mn, n, w, 1)
    of 2: direct(base, mn, n, w, 2)
    else: direct(base, mn, n, w, 3)
    finish(mn, work, n, w, r)
    for i in 0 ..< 2*r: copyRow(base + i*S, base + (n + i)*S, w)
    y += n

proc contrastBlocks(w, h, r: int) =
  let
    win = 2*r + 1
    (base, mn, work) = workspace(2*win + Group + 2, w, r)
    p = base + Group*S
    q = p + win*S
    st = q + win*S
  # Bloco 0 cobre as linhas -r..r; as negativas não existem.
  let n0 = min(h, r + 1)
  readRows(p + (r - Group)*S, S, w, n0)
  suffix(p + r*S, q + r*S, n0, w)

  var
    y = 0
    j = 0                       # posição dentro do bloco
    top = -r                    # linha da imagem em j = 0
    held = 0                    # linhas à espera da passada horizontal
  while y < h:
    let still = top + j < 0
    var n = min(min(min(Group, win - j), h - y), Batch - held)
    if still: n = min(n, r - j)
    let
      line = top + win + j      # primeira linha nova do próximo bloco
      nraw = max(0, min(n, h - line))
      raw = p + (j - Group)*S
      to = mn + held*Ms
      last = j + n == win
    readRows(raw, S, w, nraw)
    if still: forward(p + r*S, q + r*S, raw, st, to, n, nraw, w, j == 0, last, true)
    else: forward(p + j*S, q + j*S, raw, st, to, n, nraw, w, j == 0, last, false)
    y += n
    j += n
    held += n
    if held == Batch or y == h:
      finish(mn, work, held, w, r)
      held = 0
    if last:
      j = 0
      top += win
      suffix(p, q, min(win, h - top), w)

proc contrast*(w, h, r: int) =
  if r == 0: blank(w, h)
  elif r <= MaxDirect: contrastDirect(w, h, r)
  else: contrastBlocks(w, h, r)
