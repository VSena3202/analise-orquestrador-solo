## Operação 2 para raios 1 a 7, em que a soma da janela cabe em 16 bits.
##
## A linha é tratada em colunas pares e ímpares, cada metade em vetores de
## palavras. As janelas de x e x+1 têm 2r pixels em comum, somados aos pares de
## bytes vizinhos. A soma vertical é deslizante, por faixas de 32 colunas. A
## divisão é multiplicação pelo inverso com deslocamento, verificada para todos
## os divisores e todas as somas em tests/check_reciprocal.nim.

import simd, io

const
  MaxR* = 7
  Batch = 32                    # linhas por leitura
  Ring = 64                     # linhas de somas horizontais retidas
  Raw = 2048 + 64               # passo das linhas de entrada
  Half = 1024*2 + 32            # bytes por metade (par ou ímpar) de uma linha
  Row = 2*Half
  Entry = 6*32                  # viés, inverso e escala, x par e x ímpar

type Divider* = object
  ## round(s/n) = ((s + bias) * m) shr (16 + shift), com empates para cima.
  m*, shift*, bias*: int

func divider*(n: int): Divider =
  ## Para 3 <= n <= 225: maior deslocamento em que m cabe em 16 bits. O inverso é
  ## arredondado para cima; se o erro não couber em 16 bits de dividendo, usa-se
  ## o inverso por baixo com uma unidade a mais no dividendo.
  result.bias = n div 2
  while (2 shl result.shift) < n: inc result.shift
  let p = 65536 shl result.shift
  result.m = (p + n - 1) div n
  if result.m*n - p > 1 shl result.shift:
    dec result.m
    inc result.bias

template put16(p, v: int) = cast[ptr uint16](p)[] = cast[uint16](v)

proc horizontal(dst, src, tmp, w: int, r: static int) =
  ## Grava em dst as somas de 2r+1 pixels centradas em cada coluna.
  let
    one = set8(cchar(1))
    low = set16(0x00FF)
  var x = 0
  when r > 1:
    # tmp[k] = p(2k) + p(2k+1), a contar da coluna 1-r.
    template pairs(o: static int) =
      store(tmp + x + o, maddubs(load(src + x + o + 1 - r), one))
    while x + 128 < w + 2*r:
      unroll4(k): pairs(32*k)
      x += 128
    while x < w + 2*r:
      pairs(0)
      x += 32
    x = 0
  template sums(o: static int) =
    block:
      var v = when r > 1: load(tmp + x + o) else: maddubs(load(src + x + o), one)
      when r > 1: v = add16(v, load(tmp + x + o + 2))
      when r > 2: v = add16(v, load(tmp + x + o + 4))
      when r > 3: v = add16(v, load(tmp + x + o + 6))
      when r > 4: v = add16(v, load(tmp + x + o + 8))
      when r > 5: v = add16(v, load(tmp + x + o + 10))
      when r > 6: v = add16(v, load(tmp + x + o + 12))
      store(dst + x + o, add16(v, load(src + x + o - r) and low))
      store(dst + Half + x + o, add16(v, load(src + x + o + r + 1) and low))
  while x + 128 <= w:
    unroll4(k): sums(32*k)
    x += 128
  while x < w:
    sums(0)
    x += 32

proc plain(state, dst, fresh, old, n: int, d: Divider) {.inline.} =
  ## n linhas de uma faixa de 32 colunas com divisor constante.
  let
    m = set16(cast[cshort](uint16(d.m)))
    right = low128(setr64(d.shift, 0, 0, 0))
    left = low128(setr64(8 - d.shift, 0, 0, 0))
    odd = set16(cast[cshort](0xFF00'u16))
  var
    e = load(state)
    o = load(state + 32)
    a = fresh
    b = old
    q = dst
  template row(k: static int) =
    e = add16(sub16(e, load(b + k*Row)), load(a + k*Row))
    o = add16(sub16(o, load(b + k*Row + Half)), load(a + k*Row + Half))
    store(q + k*Raw, blendv(srlv16(mulhiu16(e, m), right),
                            sllv16(mulhiu16(o, m), left), odd))
  var i = n
  while i >= 8:
    unroll8(k): row(k)
    a += 8*Row
    b += 8*Row
    q += 8*Raw
    i -= 8
  while i > 0:
    row(0)
    a += Row
    b += Row
    q += Raw
    dec i
  store(state, e)
  store(state + 32, o)

proc bordered(state, dst, fresh, old, table: int) =
  ## Uma linha de uma faixa com divisores variáveis por coluna.
  let
    e = add16(sub16(load(state), load(old)), load(fresh))
    o = add16(sub16(load(state + 32), load(old + Half)), load(fresh + Half))
  store(state, e)
  store(state + 32, o)
  template quotient(v: V, t: int): V =
    mulhiu16(mulhiu16(add16(v, load(t)), load(t + 32)), load(t + 64))
  store(dst, quotient(e, table) or sll16(quotient(o, table + 96), 8))

proc fetch(first, n, w, h, r, raw, sums, tmp: int) =
  ## Lê as linhas first ..< first+n e calcula suas somas; além do fim, zeros.
  let m = max(0, min(n, h - first))
  readRows(raw, Raw, w, m)
  template each(r: static int) =
    for i in 0 ..< m:
      horizontal(sums + ((first + i) and (Ring - 1))*Row, raw + i*Raw, tmp, w, r)
  case r
  of 1: each(1)
  of 2: each(2)
  of 3: each(3)
  of 4: each(4)
  of 5: each(5)
  of 6: each(6)
  else: each(7)
  for i in m ..< n:
    let p = sums + ((first + i) and (Ring - 1))*Row
    fill(p, (w + 31) and not 31, 0)
    fill(p + Half, (w + 31) and not 31, 0)

proc smoothNarrow*(w, h, r: int) =
  ## Exige 1 <= r <= MaxR, w > 2r e h > 2r.
  let
    win = 2*r + 1
    s = (w + 31) and not 31
    base = arena(64 + Batch*Raw + Batch*Raw + Ring*Row + 2*Raw + Raw + 4*(r + 1)*Entry + 64)
    raw = base + 64                       # margens de zeros nos dois lados
    outp = raw + Batch*Raw
    sums = outp + Batch*Raw               # somas horizontais, em anel
    state = sums + Ring*Row               # soma da janela + viés, por faixa
    tmp = state + 2*Raw
    tables = tmp + Raw
    full = divider(win*win)

  for i in 0 ..< Batch:
    fill(raw + i*Raw - 32, 32, 0)
    fill(raw + i*Raw + w, 32, 0)
  for i in Ring - win ..< Ring:           # linhas acima da imagem
    fill(sums + i*Row, s, 0)
    fill(sums + i*Row + Half, s, 0)

  # Tabela [faixa][altura da janela]: faixa 0 é interna; as demais tocam a
  # borda esquerda ou a direita.
  template edgeStrip(x: int): bool = x < r or x + 32 + r > w
  block:
    var div2: array[MaxR + 1, array[MaxR + 1, Divider]]
    for a in 0 .. r:
      for b in 0 .. a:
        let d = divider((r + 1 + a)*(r + 1 + b))
        div2[a][b] = d
        div2[b][a] = d
    var
      t = tables
      x = -32
    while x < s:
      if x < 0 or edgeStrip(x):
        for a in 0 .. r:
          let
            ny = r + 1 + a
            d = div2[a][r]
          for half in 0 .. 1:
            let u = t + half*96
            store(u, set16(cast[cshort](d.bias - full.bias)))
            store(u + 32, set16(cast[cshort](uint16(d.m))))
            store(u + 64, set16(cast[cshort](uint16(65536 shr d.shift))))
          if x >= 0:
            template fix(c: int) =
              let
                nx = min(c + r, w - 1) - max(c - r, 0) + 1
                d = div2[a][nx - r - 1]
                u = t + (c and 1)*96 + ((c - x) and not 1)
              put16(u, d.bias - full.bias)
              put16(u + 32, d.m)
              put16(u + 64, 65536 shr d.shift)
            for c in x ..< min(x + 32, r): fix(c)
            for c in max(x, w - r) ..< min(x + 32, w): fix(c)
          t += Entry
      x += 32

  fetch(0, r, w, h, r, raw, sums, tmp)
  block:
    var x = 0
    while x < s:
      var
        e = set16(cshort(full.bias))
        o = e
      for i in 0 ..< r:
        e = add16(e, load(sums + i*Row + x))
        o = add16(o, load(sums + i*Row + Half + x))
      store(state + 2*x, e)
      store(state + 2*x + 32, o)
      x += 32

  var y = 0
  while y < h:
    # O primeiro lote é menor para que os demais comecem alinhados no anel.
    let n = min(Batch - ((y + r) and (Batch - 1)), h - y)
    fetch(y + r, n, w, h, r, raw, sums, tmp)
    # Trechos contíguos no anel e com a mesma classe vertical.
    var i = 0
    while i < n:
      let
        yy = y + i
        a = (yy + r) and (Ring - 1)
        b = (yy + r - win) and (Ring - 1)
        fresh = sums + a*Row
        old = sums + b*Row
        inner = yy >= r and yy + r < h
        k = if inner: min(min(n - i, h - r - yy), Ring - max(a, b)) else: 1
        level = min(yy + r, h - 1) - max(yy - r, 0) - r
        dst = outp + i*Raw
      var
        x = 0
        t = tables
      while x < s:
        let st = state + 2*x
        if edgeStrip(x):
          t += (r + 1)*Entry
          for j in 0 ..< k:
            bordered(st, dst + j*Raw + x, fresh + j*Row + x, old + j*Row + x, t + level*Entry)
        elif inner: plain(st, dst + x, fresh + x, old + x, k, full)
        else: bordered(st, dst + x, fresh + x, old + x, tables + level*Entry)
        x += 32
      i += k
    writeRows(outp, Raw, w, n)
    y += n
