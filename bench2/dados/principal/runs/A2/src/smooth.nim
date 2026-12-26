## Operação 2: média na janela recortada, com empates para cima.
##
## Raios até 7 seguem por smooth_narrow. Para os demais:
##
## Blocos de 32 linhas são transpostos, de modo que a soma horizontal deslizante
## avança 32 linhas por vetor. Ela opera sobre a diferença entre cada linha nova
## e a que sai da janela (2r+1 linhas antes), logo já fornece a variação da soma
## da janela inteira. Faixas de 32 colunas voltam à ordem de linhas e acumulam a
## soma vertical em inteiros exatos.
##
## Divisão exata: a soma S < 2^22 é mantida somada aos bits de 2^23, formando
## diretamente o float 2^23+S. fmadd(2^23+S, M, -2^23*M) é S*M com um único
## arredondamento, M ~ 1/N. Para N par, M ~ (1+2^-23)/N resolve os empates para
## cima; para N ímpar não há empates.
## tests/check_reciprocal.nim verifica todos os N e todas as fronteiras.

import simd, io, smooth_narrow

const
  B = 32                        # linhas por bloco e colunas por faixa
  Margin = 96                   # zeros de cada lado das linhas de entrada
  In = 2048 + 2*Margin          # passo das linhas de entrada
  Out = 2048                    # passo das linhas de saída
  Kept = 192                    # passo do anel transposto: até 160 linhas + cópia
  Bias = 0x4B000000             # bits de 2^23 em float32

type
  Vec = array[8, float32]
  Tables = object
    m, k: array[B, Vec]         # fatores por linha, colunas internas
    edge: array[4*B, Vec]       # fatores por linha e coluna, cantos

var tb {.noinit.}: Tables

func reciprocal*(n: int): float32 =
  ## Fator M para n >= 1 pixels na janela.
  let one = if (n and 1) == 0: 1'f32 + 1'f32/8388608'f32 else: 1'f32
  one / float32(n)

type Factors = enum
  fixed                         # um só fator para o bloco
  perRow                        # varia com a linha
  perColumn                     # varia com a coluna
  perPixel                      # varia com ambas

func pairOffset(i: int): int =
  ## Posição em `dh[coluna]` das linhas 2i e 2i+1: unpacklo/hi deixam as linhas
  ## na ordem 0..7, 16..23, 8..15, 24..31.
  case i shr 2
  of 1: 4*i + 16
  of 2: 4*i - 16
  else: 4*i

proc vertical(state, dh, dst, et: int, kind: static Factors) =
  ## Consome dh para uma faixa de 32 colunas e grava 32 linhas de médias.
  let
    mt = cast[int](addr tb.m)
    kt = cast[int](addr tb.k)
    # Dwords 0..3 e 4..7 de cada coleta: colunas 0..3 e 16..19, que os
    # empacotamentos finais põem em ordem.
    d1 = dh + 256
    d2 = dh + 512
    d3 = dh + 768
    low = set32(1)
    m0 = loadF(mt)
    k0 = loadF(kt)
    two23 = setf(8388608'f32)
  var
    a0 = load(state)
    a1 = load(state + 32)
    a2 = load(state + 64)
    a3 = load(state + 96)

  template mean(a: V, row, c: static int): V =
    when kind == fixed: roundF(fmadd(asF(a), m0, k0))
    elif kind == perRow: roundF(fmadd(asF(a), loadF(mt + 32*row), loadF(kt + 32*row)))
    elif kind == perColumn: roundF(mulf(subf(asF(a), two23), loadF(et + 32*c)))
    else: roundF(mulf(subf(asF(a), two23), loadF(et + 128*row + 32*c)))

  template emit(row: static int, a0, a1, a2, a3: V) =
    store(dst + row*Out, packus16(packs32(mean(a0, row, 0), mean(a1, row, 1)),
                                packs32(mean(a2, row, 2), mean(a3, row, 3))))

  template pair(i: static int) =
    # Cada dword coletado traz duas linhas consecutivas da mesma coluna. O novo
    # estado é formado antes de emitir o anterior para liberar o registrador.
    let
      idx = stepIndex(64, pairOffset(i))
      g0 = gather(dh, idx)
      g1 = gather(d1, idx)
      g2 = gather(d2, idx)
      g3 = gather(d3, idx)
      b0 = add32(a0, madd16(g0, low))
      b1 = add32(a1, madd16(g1, low))
      b2 = add32(a2, madd16(g2, low))
      b3 = add32(a3, madd16(g3, low))
    when i > 0: emit(2*i - 1, a0, a1, a2, a3)
    a0 = add32(b0, sra32(g0, 16))
    a1 = add32(b1, sra32(g1, 16))
    a2 = add32(b2, sra32(g2, 16))
    a3 = add32(b3, sra32(g3, 16))
    emit(2*i, b0, b1, b2, b3)

  unroll8(i):
    block: pair(i)
  unroll8(j):
    block: pair(j + 8)
  store(state, a0)
  store(state + 32, a1)
  store(state + 64, a2)
  store(state + 96, a3)
  emit(31, a0, a1, a2, a3)

proc accumulate(state, dh: int) =
  ## Como `vertical`, sem emitir linhas (bloco todo acima da imagem).
  let both = set16(1)
  for c in 0 ..< 4:
    let d = dh + 256*c
    var a = load(state + 32*c)
    unroll8(i): a = add32(a, madd16(gather(d, stepIndex(64, 4*i)), both))
    unroll8(j): a = add32(a, madd16(gather(d, stepIndex(64, 4*j + 32)), both))
    store(state + 32*c, a)

proc reciprocals(n: F): F {.inline.} =
  ## Versão vetorial de `reciprocal` para n >= 1.
  let even = andnot(roundF(n), set32(1))
  divf(asF(add32(asV(setf(1)), even)), n)

proc slide(src, tnew, old, ex, back, dh, carry, index, mirrorAt: int,
           mirror: static int) =
  ## Faz entrar 32 colunas a partir de `src` e grava em dh a variação
  ## da soma para as 32 linhas novas. `tnew` é a posição das linhas novas na
  ## primeira coluna do anel, `old` a distância até as que saem e `back` o
  ## tamanho das 2r+1 diferenças anteriores. `index` aponta os índices da
  ## primeira coleta e o avanço entre coletas.
  let
    signs = set16(cast[cshort](0xFF01'u16))
    q1 = src + 4*In
    q2 = src + 8*In
    q3 = src + 12*In
    exOld = ex - back
    o = tnew + old
    again = tnew + mirrorAt
  var
    h0 = load(carry)
    h1 = load(carry + 32)
    idx = load(index)
  unroll8(g):
    block:
      let
        g0 = gather(src, idx)
        g1 = gather(q1, idx)
        g2 = gather(q2, idx)
        g3 = gather(q3, idx)
      transpose4(g0, g1, g2, g3, c0, c1, c2, c3)
      template enter(a: V, k: static int) =
        const
          e = 64*(4*g + k)
          at = Kept*(4*g + k)
        store(tnew + at, a)
        when mirror == 16: store128(again + at, a)
        elif mirror == 32: store(again + at, a)
        let
          e0 = maddubs(unlo8(a, load(o + at)), signs)
          e1 = maddubs(unhi8(a, load(o + at)), signs)
        store(ex + e, e0)
        store(ex + e + 32, e1)
        h0 = add16(h0, sub16(e0, load(exOld + e)))
        h1 = add16(h1, sub16(e1, load(exOld + e + 32)))
        store(dh + e, h0)
        store(dh + e + 32, h1)
      enter(c0, 0)
      enter(c1, 1)
      enter(c2, 2)
      enter(c3, 3)
      when g < 7: idx = add32(idx, load(index + 32))
  store(carry, h0)
  store(carry + 32, h1)

proc smooth*(w, h, r: int) =
  if r == 0:
    let base = arena(B*w)
    var y = 0
    while y < h:
      let n = min(B, h - y)
      readExact(base, n*w)
      writeExact(base, n*w)
      y += n
    return
  if r <= MaxR and w > 2*r and h > 2*r:
    smoothNarrow(w, h, r)
    return

  let
    win = 2*r + 1
    s = (w + 31) and not 31
    ring = (win + 63) and not 31          # linhas transpostas retidas
    # A janela antiga de 32 linhas passa do fim do anel por `over` linhas, daí a
    # cópia do início do anel após o fim.
    over = 32 - (win and 31)
    # As colunas entram em faixas de 32, com r colunas de avanço em relação ao
    # centro; `lead` delas, fora da imagem, alinham a primeira faixa.
    lead = ((r + B - 1) and not (B - 1)) - r
    before = (win + lead)*64
    span = lead + s + r
    base = arena(B*In + B*Out + 12*s + before + (s + r)*64 + span*Kept + 32 + B*64 + 128)
    buf = base + Margin                   # linhas novas, com margens de zeros
    outp = base + B*In
    state = outp + B*Out                  # 2^23 + soma da janela, por coluna
    spans = state + 4*s                   # colunas presentes na janela
    inner = spans + 4*s                   # inverso para janela vertical cheia
    ex = inner + 4*s + before             # diferenças novo-velho por coluna
    ring0 = ex + (s + r)*64               # anel de linhas transpostas
    tr = ring0 + lead*Kept                # idem, a partir da coluna 0
    dh = ring0 + span*Kept + 32           # variação da soma, por coluna e linha
    carry = dh + B*64                     # variação corrente entre faixas
    index = carry + 64
    # Os blocos de entrada são deslocados para que os de saída comecem na linha 0;
    # os `idle` primeiros só acumulam.
    idle = (r + B - 1) div B
    nblocks = idle + (h + B - 1) div B
  store(index, stepIndex(In))
  store(index + 32, set32(4))
  fill(ring0, span*Kept, 0)
  fill(base, B*In, 0)
  fill(ex - before, before, 0)
  block:
    let b = set32(Bias)
    var x = 0
    while x < 4*s:
      store(state + x, b)
      x += 32
    x = 0
    while x < 4*s:
      storeF(spans + x, setf(cfloat(win)))
      x += 32
    template span(x: int) =
      # Mesma permutação de colunas usada por `vertical`.
      let
        t = x and 31
        slot = (x - t) + ((t and 12) shl 1) + (t and 3) + (if t >= 16: 4 else: 0)
        nx = min(x + r, w - 1) - max(x - r, 0) + 1
      cast[ptr float32](spans + 4*slot)[] = float32(max(nx, 1))
    for x in 0 ..< min(r, s): span(x)
    for x in max(r, w - r) ..< s: span(x)
    x = 0
    while x < 4*s:
      storeF(inner + x, reciprocals(mulf(loadF(spans + x), setf(cfloat(win)))))
      x += 32

  for b in 0 ..< nblocks:
    let
      top = r + (b - idle)*B              # primeira linha nova, talvez negativa
      pos = b*B mod ring
      old = (pos + ring - win mod ring) mod ring
      mirror = if pos != 0: 0 elif over <= 16: 16 else: 32
      y0 = top - r                        # linha de saída da posição 0
      skip = max(0, min(B, -top))         # linhas novas acima e
      stop = max(skip, min(B, h - top))   # até o fim da imagem
      full = y0 >= r and y0 + B - 1 + r < h
    readRows(buf + skip*In, In, w, stop - skip)
    for i in stop ..< B: fill(buf + i*In, w, 0)

    var ny: array[B, int]
    for i in 0 ..< (if full: 1 else: B):
      let y = y0 + i
      # Linhas fora da imagem são descartadas; basta um fator finito.
      ny[i] = max(1, min(y + r, h - 1) - max(y - r, 0) + 1)
      let m = reciprocal(ny[i]*win)
      storeF(cast[int](addr tb.m[i]), setf(m))
      storeF(cast[int](addr tb.k[i]), setf(-8388608'f32*m))

    template enter(c: int) =
      ## Entram as colunas c ..< c+32.
      template go(m: static int) =
        slide(buf + c, tr + c*Kept + pos, old - pos, ex + c*64, win*64, dh, carry,
              index, ring, m)
      case mirror
      of 0: go(0)
      of 16: go(16)
      else: go(32)

    store(carry, zero())
    store(carry + 32, zero())
    var x = -lead - r
    while x < 0:
      enter(x + r)
      x += B
    while x < s:
      enter(x + r)
      let
        st = state + 4*x
        dst = outp + x
      if b < idle: accumulate(st, dh)
      elif x >= r and x + r + B <= w:
        if full: vertical(st, dh, dst, 0, fixed)
        else: vertical(st, dh, dst, 0, perRow)
      elif full: vertical(st, dh, dst, inner + 4*x, perColumn)
      else:
        for i in 0 ..< B:
          let f = setf(cfloat(ny[i]))
          for k in 0 ..< 4:
            storeF(cast[int](addr tb.edge[4*i + k]),
                   reciprocals(mulf(loadF(spans + 4*x + 32*k), f)))
        vertical(st, dh, dst, cast[int](addr tb.edge), perPixel)
      x += B

    if b >= idle: writeRows(outp, Out, w, min(B, h - y0))
