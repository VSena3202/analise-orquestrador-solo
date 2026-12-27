## Operação 5: distância Manhattan saturada, separável em passadas de min(d, viz+1).
##
## Blocos de 32 linhas são transpostos para que as passadas horizontais avancem 32
## linhas por instrução. A informação que vem de baixo só alcança 254 linhas, então
## basta um anel de 9 blocos: cada bloco novo é propagado para cima, por faixa de 32
## colunas, até deixar de melhorar algum pixel; depois o bloco mais antigo é final.
import simd, rowio

const
  B = 32
  Ring = 9

proc horizontal[S: static int](p, t: Bytes, w: int) {.noinline.} =
  ## Distância dentro da linha para 32 linhas; t guarda a passada da esquerda.
  let one = set1x8(cchar(1))
  let zero = zero256()
  var run = eq8(zero, zero)
  let cols = (w + 15) and not 15
  var x = 0
  while x < cols:
    let a = p +! x
    let q = t +! (x * 32)
    template rows(i: static int): M256i =
      inserti128(cast256(load16(a +! (i * S))), load16(a +! ((i + 16) * S)), 1)
    template column(i: static int, v: M256i) =
      run = andnot(eq8(v, zero), adds8(run, one))
      store(q +! (i * 32), run)
    transposeStream(rows, column)
    x += 16
  run = eq8(zero, zero)
  while x > 0:
    x -= 16
    var v {.noinit.}: array[16, M256i]
    let q = t +! (x * 32)
    unroll(i, 0, 15):
      run = min8(adds8(run, one), load(q +! ((15 - i) * 32)))
      v[15 - i] = run
    let a = p +! x
    template columns(i: static int): M256i = v[i]
    template row(i: static int, r: M256i) =
      let u = r
      store16(a +! (i * S), cast128(u))
      store16(a +! ((i + 16) * S), extracti128(u, 1))
    transposeStream(columns, row)

proc run[S: static int](w, h: int) =
  let
    blocks = (h + B - 1) div B
    slots = min(Ring, blocks)
    blockSize = B * S
    tOff = slots * blockSize
    size = tOff + ((w + 15) and not 15) * 32
    mem = cast[Bytes](mapMem(size))
    one = set1x8(cchar(1))
    ff = eq8(one, one)
  template slot(b: int): Bytes = mem +! ((b mod Ring) * blockSize)
  template flushBlock(b: int) =
    writeRows(slot(b), S, w, min(B, h - b * B))
  for b in 0..<blocks:
    let cur = slot(b)
    let n = min(B, h - b * B)
    readRows(cur, S, w, n)
    if (w and 15) != 0:         # colunas de folga não podem parecer fontes
      for i in 0..<n: store16(cur +! (i * S + w), cast128(ff))
    if n < B:                   # linhas inexistentes também não
      for i in n..<B:
        for x in countup(0, S - 1, 32): store(cur +! (i * S + x), ff)
    horizontal[S](cur, mem +! tOff, w)
    let above = if b > 0: slot(b - 1) +! ((B - 1) * S) else: nil
    var x = 0
    while x < w:
      let p = cur +! x
      var d = if b > 0: load(above +! x) else: ff
      template down(a: Bytes) =
        d = min8(adds8(d, one), load(a))
        store(a, d)
      template up(a: Bytes) =
        d = min8(adds8(d, one), load(a))
        store(a, d)
      unroll(i, 0, B - 1): down(p +! (i * S))
      # a última linha já está correta para o bloco: sobe a partir dela
      unroll(i, 1, B - 1): up(p +! ((B - 1 - i) * S))
      # propaga para os blocos anteriores ainda não enviados
      var k = b - 1
      block climb:
        while k >= 0 and k > b - Ring:
          var q = slot(k) +! (blockSize - 4 * S + x)
          for g in 0..7:
            up(q +! (3 * S))
            up(q +! (2 * S))
            up(q +! S)
            let nd = adds8(d, one)
            let old = load(q)
            let m = min8(nd, old)
            if movemask8(eq8(m, old)) == -1: break climb
            d = m
            store(q, m)
            q = q +! (-4 * S)
          dec k
      x += 32
    if b >= Ring - 1: flushBlock(b - (Ring - 1))
  for b in max(0, blocks - (Ring - 1))..<blocks: flushBlock(b)
  unmapMem(mem, size)

proc distance*(w, h: int) =
  # Passo entre linhas constante em compilação: endereçamento sem aritmética extra.
  if w <= 512: run[544](w, h)
  elif w <= 1024: run[1056](w, h)
  else: run[2080](w, h)
