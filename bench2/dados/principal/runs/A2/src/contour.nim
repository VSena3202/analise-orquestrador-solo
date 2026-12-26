## Operação 3: Sobel com |Gx|+|Gy| e borda replicada.
##
## Com B(x,y) = soma do quadrado 2x2 de canto superior esquerdo (x,y):
##   Gx+Gy = 2*(B(x,y) - B(x-1,y-1))   e   Gx-Gy = 2*(B(x,y-1) - B(x-1,y)).
## Como |a|+|b| = max(|a+b|, |a-b|), a saída é o maior módulo das diferenças
## diagonais de 2B, saturado em 255. Colunas pares e ímpares ocupam vetores
## separados de palavras de 16 bits, o que dispensa conversões de largura.
##
## Os passos entre linhas são constantes para que todo acesso do laço interno use
## só dois registradores de endereço.

import simd, io

const
  Chunk = 32                    # linhas por leitura
  Group = 8                     # linhas produzidas por passada
  S = 2048 + 64                 # passo entre linhas
  OutAt = (Chunk + 2)*S         # saída em relação à linha de entrada anterior
  # Vetores de trabalho: 2B nas colunas ímpares das linhas do grupo, sendo OddAt
  # a linha anterior ao grupo e, ao final da passada, a última dele. A palavra
  # em -2 corresponde a x = -1.
  OddAt = 0
  EvenAt = Group*S              # 2B nas colunas pares da linha anterior
  PairEvenAt = EvenAt + S       # 2*(p(x)+p(x+1)) da última linha lida, x par
  PairOddAt = PairEvenAt + S    # idem, x ímpar

template setLeft(p, v: int) = cast[ptr uint16](p - 2)[] = uint16(v)

proc group(lines, work, w, lastLeft: int) =
  ## Consome `Group` linhas a partir de `lines` e produz outras tantas saídas, que
  ## correspondem às linhas anteriores a cada uma. `lastLeft` é 2B em x = -1 na
  ## última delas, gravado só depois de lido o valor antigo.
  let
    two = set8(cchar(2))
    weave = setr64(0x0B030A0209010800, 0x0F070E060D050C04,
                   0x0B030A0209010800, 0x0F070E060D050C04)
  var
    p = lines
    z = work
    above = load(work + OddAt - 2)
  setLeft(work + OddAt, lastLeft)
  let e = lines + w

  template strip(o: static int) =
    var
      be = load(z + EvenAt + o)
      bo = load(z + OddAt + o)
      pe, po: V
    template row(k: static int) =
      let
        ne = maddubs(load(p + k*S + o), two)
        no = maddubs(load(p + k*S + o + 1), two)
        ce = add16(ne, when k == 0: load(z + PairEvenAt + o) else: pe)
        co = add16(no, when k == 0: load(z + PairOddAt + o) else: po)
        diag = when k == 0: above else: load(z + k*S + o - 2)
      const cur = when k == Group - 1: OddAt else: (k + 1)*S
      when k == Group - 1:
        # Guarda a janela antiga que a próxima faixa ainda precisa ler.
        above = load(z + OddAt + o + 30)
      store(z + cur + o, co)
      let
        me = max16(abs16(sub16(ce, diag)),
                   abs16(sub16(be, load(z + cur + o - 2))))
        mo = max16(abs16(sub16(co, be)), abs16(sub16(bo, ce)))
      store(p + k*S + o + OutAt, shuf8(packus16(me, mo), weave))
      pe = ne
      po = no
      be = ce
      bo = co
    row(0)
    row(1)
    row(2)
    row(3)
    row(4)
    row(5)
    row(6)
    row(7)
    store(z + PairEvenAt + o, pe)
    store(z + PairOddAt + o, po)
    store(z + EvenAt + o, be)

  while p + 64 <= e:
    block: strip(0)
    block: strip(32)
    p += 64
    z += 64
  while p < e:
    block: strip(0)
    p += 32
    z += 32

proc contour*(w, h: int) =
  let
    prev = arena(64 + OutAt + (Chunk + 1)*S + (Group + 3)*S) + 64 # última linha consumida
    lines = prev + S
    outp = lines + OutAt
    work = outp + Chunk*S
    two = set8(cchar(2))

  readExact(prev, w)
  byteAt(prev + w) = byteAt(prev + w - 1)
  block:
    # A linha -1 replica a linha 0.
    var x = 0
    while x < w:
      let
        e = maddubs(load(prev + x), two)
        o = maddubs(load(prev + x + 1), two)
      store(work + PairEvenAt + x, e)
      store(work + PairOddAt + x, o)
      store(work + EvenAt + x, add16(e, e))
      store(work + OddAt + x, add16(o, o))
      x += 32
    setLeft(work + OddAt, 8*int(byteAt(prev)))

  var
    first = int(byteAt(prev))
    y = 0
  while y < h:
    let
      n = min(Chunk, h - y)     # saídas y ..< y+n usam as linhas y+1 .. y+n
      fresh = min(n, h - 1 - y)
    readRows(lines, S, w, fresh)
    for i in 0 ..< fresh:
      let p = lines + i*S
      byteAt(p + w) = byteAt(p + w - 1)
    if fresh < n: copyRow(lines + fresh*S, lines + (fresh - 1)*S, w + 1)

    var p = lines
    while p < lines + n*S:
      for k in 0 ..< Group - 1:
        let b = int(byteAt(p + k*S))
        setLeft(work + (k + 1)*S, 4*(first + b))
        first = b
      let b = int(byteAt(p + (Group - 1)*S))
      group(p, work, w, 4*(first + b))
      first = b
      p += Group*S
    # Só é preciso conservar a última linha para replicá-la no fim do quadro.
    if y + n == h - 1: copyRow(prev, lines + (n - 1)*S, w + 1)
    writeRows(outp, S, w, n)
    y += n
