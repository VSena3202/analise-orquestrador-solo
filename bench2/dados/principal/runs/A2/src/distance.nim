## Operação 5: distância Manhattan saturada em 255.
##
## A distância L1 é separável. Cada bloco de 32 linhas é transposto, recebe as
## varreduras horizontais nos dois sentidos (32 linhas por vetor), volta à ordem
## original já com a varredura descendente e guarda um resumo `R` da influência
## do bloco sobre as linhas acima dele. Como o resultado satura em 255, bastam os
## oito blocos seguintes para concluir um bloco; o quadro nunca fica inteiro na
## memória.

import simd, io

const
  B = 32                        # linhas por bloco
  ahead = 8                     # blocos seguintes que ainda influem em um bloco
  S = 2048                      # passo entre linhas, constante para endereçar por
                                # deslocamento imediato

proc finishStrip(a, r, n, f, last, ring: int, width: static int) {.inline.} =
  var acc {.noinit.}: array[width, V]
  for k in 0 ..< width: acc[k] = ones()
  let step = set8(cchar(B))
  for i in countdown(last, f + 1):
    let ri = r + (i mod ring) * S
    for k in 0 ..< width: acc[k] = minu8(addsu8(acc[k], step), load(ri + 32*k))
  let one = set8(cchar(1))
  var
    p = a + n * S
    left = n
  template row(at: static int) =
    for k in 0 ..< width:
      acc[k] = minu8(addsu8(acc[k], one), load(p + at*S + 32*k))
      store(p + at*S + 32*k, acc[k])
  while left >= 8:
    row(-1); row(-2); row(-3); row(-4); row(-5); row(-6); row(-7); row(-8)
    p -= 8*S
    left -= 8
  while left > 0:
    row(-1)
    p -= S
    dec left

proc distance*(w, h: int) =
  let
    s = (w + 31) and not 31
    w8 = (w + 7) and not 7
    nblocks = (h + B - 1) div B
    ring = min(ahead + 1, nblocks)
    base = arena(64 + ring*B*S + 64 + B*(s + 8) + ring*S + S + B*B)
    a = base + 64
    d = a + ring*B*S + 64
    r = d + B*(s + 8)
    down = r + ring*S
    ramp = down + S                       # vetores constantes 0, 1, ..., 31
    one = set8(cchar(1))
  fill(down, s, 255)
  for i in 0 ..< B: fill(ramp + B*i, B, uint8(i))

  template finish(f: int) =
    let
      p = a + (f mod ring)*B*S
      last = min(f + ahead, nblocks - 1)
      n = min(B, h - f*B)
    var x = 0
    while x + 256 <= s:
      finishStrip(p + x, r + x, n, f, last, ring, 8)
      x += 256
    while x < s:
      finishStrip(p + x, r + x, n, f, last, ring, 1)
      x += 32
    writeRows(p, S, w, n)

  for b in 0 ..< nblocks:
    if b > ahead: finish(b - ahead - 1)
    let
      p = a + (b mod ring)*B*S
      n = min(B, h - b*B)
    readExact(p, n*w)
    # Linhas inexistentes no último bloco não contêm fontes.
    if n < B: fill(p + n*w, (B - n)*w, 1)

    # Transposição e varredura da esquerda para a direita.
    block:
      let
        p1 = p + 4*w
        p2 = p + 8*w
        p3 = p + 12*w
      var idx = stepIndex(w)
      var acc = ones()
      var q = d
      let e = d + B*w8
      while q < e:
        template group(c: static int) =
          let
            g0 = gather(p, idx)
            g1 = gather(p1, idx)
            g2 = gather(p2, idx)
            g3 = gather(p3, idx)
          idx = add32(idx, set32(4))
          transpose4(g0, g1, g2, g3, c0, c1, c2, c3)
          acc = andnot(eq8(c0, zero()), addsu8(acc, one))
          store(q + 32*c, acc)
          acc = andnot(eq8(c1, zero()), addsu8(acc, one))
          store(q + 32*c + 32, acc)
          acc = andnot(eq8(c2, zero()), addsu8(acc, one))
          store(q + 32*c + 64, acc)
          acc = andnot(eq8(c3, zero()), addsu8(acc, one))
          store(q + 32*c + 96, acc)
        block: group(0)
        block: group(4)
        q += 256

    # Varredura da direita para a esquerda.
    block:
      for x in w ..< w8: store(d + B*x, ones())
      var acc = ones()
      var q = d + B*w8
      while q > d:
        q -= 256
        template st(k: static int) =
          acc = minu8(addsu8(acc, one), load(q + 32*k))
          store(q + 32*k, acc)
        st(7); st(6); st(5); st(4); st(3); st(2); st(1); st(0)

    # Volta à ordem de linhas, com varredura descendente e resumo do bloco.
    let
      rb = r + (b mod ring)*S
    var x = 0
    while x < s:
      var acc = load(down + x)
      var top = ones()
      let
        o = p + x
        q = d + B*x
        q1 = q + 4*B
        q2 = q + 8*B
        q3 = q + 12*B
      unroll8(i):
        let
          idx = stepIndex(B, 4*i)
          g0 = gather(q, idx)
          g1 = gather(q1, idx)
          g2 = gather(q2, idx)
          g3 = gather(q3, idx)
        transpose4(g0, g1, g2, g3, c0, c1, c2, c3)
        template row(c: V, k: static int) =
          acc = minu8(addsu8(acc, one), c)
          store(o + (4*i + k)*S, acc)
          when 4*i + k == 0: top = acc
          else: top = minu8(top, addsu8(acc, load(ramp + B*(4*i + k))))
        row(c0, 0)
        row(c1, 1)
        row(c2, 2)
        row(c3, 3)
      store(down + x, acc)
      store(rb + x, top)
      x += 32

  for f in max(0, nblocks - ahead - 1) ..< nblocks: finish(f)
