## Operação 1: reconstrução de linhas filtradas (um byte por pixel).
##
## Filtros 0, 1 e 2 são resolvidos por linha (cópia, soma de prefixos e soma com
## a linha superior). Filtros 3 e 4 dependem do vizinho esquerdo já pronto; até 32
## dessas linhas avançam juntas em frente de onda, a linha k atrasada k colunas,
## de modo que cada diagonal é um vetor. O vizinho superior de uma faixa é
##   B = (faixa anterior, se a cadeia chega a ela) + T
## onde T é a linha superior já pronta ou a soma dos resíduos de filtro 2 entre
## as duas faixas. Tudo é feito no próprio buffer de leitura.
##
## Quando há filtro 3, a onda opera sobre os complementos: a média com
## arredondamento para cima de ~A e ~B é o complemento do piso de (A+B)/2, e o
## preditor do filtro 4 comuta com o complemento.
import simd, sysio, transpor

{.push raises: [].}

const
  Cap = 128            # linhas em memória (potência de dois)
  Lote = 16            # linhas lidas por vez
  Esq = 32             # margem zerada à esquerda de cada linha
  Dir = 64             # margem descartável à direita
  Tmp = 2048 + 96      # distância entre vetores auxiliares

type
  Faixas = object
    n: int
    res, topo, saida: array[32, P]
    segue: array[32, uint8]      ## 255 se a cadeia chega à faixa anterior
    media: array[32, uint8]      ## 255 se filtro 3
    temMedia, temTopo: bool

var
  fx {.noinit.}: Faixas
  filtros {.noinit.}: array[Cap, uint8]
  pendLinha, pendFaixa {.noinit.}: array[Cap, P]

proc soma(d0, a0: P, w: int) =
  ## d += a
  var d = d0
  var a = a0
  template bloco(x: int) = st(d +! x, addb(ld(d +! x), ld(a +! x)))
  let fim = d0 +! w
  while d <% fim +! -96:
    bloco(0); bloco(32); bloco(64); bloco(96)
    d = d +! 128
    a = a +! 128
  while d <% fim:
    bloco(0)
    d = d +! 32
    a = a +! 32

proc prefixo(d0, t0: P, w: int) =
  ## Soma de prefixos no lugar: somas móveis de largura 2, 4, ..., 32 e então
  ## p[x] = p[x-32] + soma32[x]. t0: quatro vetores com margem esquerda zerada.
  var d = d0
  var t = t0
  var p = zero()
  template dois(x: int): V = addb(ld(d +! (x)), ld(d +! (x - 1)))
  template bloco(v: V, x: int) =
    block:
      var s = v
      template sobe(j: static int) =
        st(t +! (x + j * Tmp), s)
        s = addb(s, ld(t +! (x + j * Tmp - (2 shl j))))
      sobe(0); sobe(1); sobe(2); sobe(3)
      p = addb(p, s)
      st(d +! (x), p)
  let fim = d0 +! w
  # cada bloco lê seus resíduos antes que o anterior seja sobrescrito
  var v = dois(0)
  template par(x: int) =
    block:
      let v1 = dois(x + 32)
      bloco(v, x)
      v = dois(x + 64)
      bloco(v1, x + 32)
  while d <% fim +! -128:
    par(0); par(64)
    d = d +! 128
    t = t +! 128
  while d <% fim:
    let v1 = dois(32)
    bloco(v, 0)
    v = v1
    d = d +! 32
    t = t +! 32

type Onda = object
  ## Parâmetros constantes de uma frente de onda.
  ir, it: Indices                # posições dos resíduos e dos topos
  segue, corta, media: V

type Topos = array[32, V]

# As partes do laço são procs, e não um corpo único, porque o tempo de análise
# do compilador Nim cresce com o quadrado do tamanho da rotina.

proc topos4(o: var Onda, topos: var Topos, p: P, g: static int) {.inline.} =
  coluna4(p +! 4 * g, ld(addr o.it[0]), ld(addr o.it[1]), ld(addr o.it[2]),
          ld(addr o.it[3]), porColuna(), t0, t1, t2, t3)
  st(addr topos[4 * g], t0)
  st(addr topos[4 * g + 1], t1)
  st(addr topos[4 * g + 2], t2)
  st(addr topos[4 * g + 3], t3)

proc quatro(o: var Onda, topos: var Topos, q: var Quadro, a, c: var V, p, topo: P, g: static int,
            comMedia, comTopo: static bool) {.inline.} =
  ## Quatro diagonais. a: última diagonal pronta; c: o B que ela usou.
  coluna4(p +! 4 * g, ld(addr o.ir[0]), ld(addr o.ir[1]), ld(addr o.ir[2]),
          ld(addr o.ir[3]), porColuna(), r0, r1, r2, r3)
  template diagonal(j: int, r: V): V =
    when comTopo:
      let sb = alignr(a, perm2(a, a, 0x08), 15)
      let b = when comMedia: subb(sb or o.corta, topos[j])
              else: addb(sb and o.segue, topos[j])
    else:
      let b = alignr(a, perm2(a, ld(topo +! (j - 15)), 0x02), 15)
    let lo = minub(a, b)
    let hi = maxub(a, b)
    let u = subub(hi, c)
    let v = subub(c, lo)
    let pl = eqb(maxub(addub(u, u), v), v)     # 2u <= v: menor de A, B
    let ph = eqb(maxub(addub(v, v), u), u)     # 2v <= u: maior de A, B
    var pr = blendb(blendb(c, lo, pl), hi, ph)
    when comMedia:
      pr = blendb(pr, avgub(a, b), o.media)
      a = subb(pr, r)
    else:
      a = addb(pr, r)
    c = b
    when comMedia: a xor bset(255)
    else: a
  let o0 = diagonal(4 * g, r0)
  let o1 = diagonal(4 * g + 1, r1)
  let o2 = diagonal(4 * g + 2, r2)
  let o3 = diagonal(4 * g + 3, r3)
  guarda4(q, g, o0, o1, o2, o3)

proc despeja(q: var Quadro, d: int, v: static int) {.inline.} =
  template put(k: int, x: V) = st(fx.saida[k] +! d, x)
  linhas(q, v, put)

proc onda(base: P, w: int, topo0: P, comMedia, comTopo: static bool) =
  var o {.noinit.}: Onda
  var topos {.noinit.}: Topos
  var q {.noinit.}: Quadro
  for k in 0 ..< 32:
    o.ir.define(k, cast[int](fx.res[k]) - cast[int](base) - k)
    when comTopo: o.it.define(k, cast[int](fx.topo[k]) - cast[int](base) - k)
    fx.saida[k] = fx.res[k] +! -k
  o.segue = ld(addr fx.segue)
  o.corta = o.segue xor bset(255)
  o.media = ld(addr fx.media)
  var a = when comMedia: bset(255) else: zero()
  var c = a
  let fim = w + 31
  var d = 0
  while d < fim:
    let p = base +! d
    let t = topo0 +! d
    # Os topos das 32 diagonais vão antes para a memória, de onde são usados
    # como operandos: mantê-los em registradores só provocaria derramamentos.
    when comTopo:
      topos4(o, topos, p, 0); topos4(o, topos, p, 1); topos4(o, topos, p, 2); topos4(o, topos, p, 3)
      topos4(o, topos, p, 4); topos4(o, topos, p, 5); topos4(o, topos, p, 6); topos4(o, topos, p, 7)
    quatro(o, topos, q, a, c, p, t, 0, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 1, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 2, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 3, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 4, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 5, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 6, comMedia, comTopo)
    quatro(o, topos, q, a, c, p, t, 7, comMedia, comTopo)
    despeja(q, d, 0); despeja(q, d, 1); despeja(q, d, 2); despeja(q, d, 3)
    d += 32

proc escalar(w: int) =
  ## Poucas linhas pendentes: uma de cada vez.
  for k in 0 ..< fx.n:
    let d = fx.res[k]
    let t = fx.topo[k]
    let s = fx.segue[k]
    let ant = if k > 0: fx.res[k - 1] else: t
    let media = fx.media[k] != 0
    var a = 0
    var c = 0
    for x in 0 ..< w:
      let b = int((ant[x] and s) + t[x])
      var p: int
      if media: p = (a + b) shr 1
      else:
        let pa = abs(b - c)
        let pb = abs(a - c)
        let pc = abs(a + b - 2 * c)
        p = if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
      a = (p + int(d[x])) and 255
      d[x] = uint8(a)
      c = b

proc resolve(base, nula, compl: P, w, pend: int) =
  ## Completa as faixas acumuladas e as linhas de filtro 2 que dependem delas.
  let n = fx.n
  if n > 0:
    if n <= 3: escalar(w)
    else:
      for k in n ..< 32:                # faixas ociosas: tudo zero
        fx.res[k] = nula
        fx.topo[k] = nula
        fx.segue[k] = 0
        fx.media[k] = 0
        fx.temTopo = true
      if fx.temMedia:
        if fx.temTopo: onda(base, w, nil, true, true)
        else:
          let ff = bset(255)
          var x = 0
          while x < w:
            st(compl +! x, ld(fx.topo[0] +! x) xor ff)
            x += 32
          onda(base, w, compl, true, false)
      elif fx.temTopo: onda(base, w, nil, false, true)
      else: onda(base, w, fx.topo[0], false, false)
    for i in 0 ..< pend: soma(pendLinha[i], pendFaixa[i], w)
  fx.n = 0
  fx.temMedia = false
  fx.temTopo = false

proc reconstrucao*(w, h: int) =
  let s = Esq + w + Dir
  let total = (Cap + 2) * s + 4 * Tmp + 64
  let mem = allocZ(total)
  let base = mem +! Esq
  let nula = base +! Cap * s            # linha sempre zero
  let compl = nula +! s                 # topo complementado
  let tmp = compl +! s
  template linha(y: int): P = base +! (y and (Cap - 1)) * s

  var lidas, vistas, prontas, pend = 0
  var conhecida = true                  # a linha acima de `vistas` está pronta?
  var acum: P = nil                     # resíduos acumulados desde a última faixa
  var acima = nula
  fx.n = 0
  fx.temMedia = false
  fx.temTopo = false

  while prontas < h:
    let livres = min(h - lidas, Cap - 1 - (lidas - prontas))
    if vistas == lidas and livres > 0:
      let n = min(Lote, livres)
      for i in 0 ..< n:
        vecSet(2 * i, addr filtros[(lidas + i) and (Cap - 1)], 1)
        vecSet(2 * i + 1, linha(lidas + i), w)
      vecRead(2 * n, n * (w + 1))
      lidas += n
    while vistas < lidas and fx.n < 32:
      let p = linha(vistas)
      let f = filtros[vistas and (Cap - 1)]
      if f == 0: conhecida = true
      elif f == 1:
        prefixo(p, tmp, w)
        conhecida = true
      elif f == 2:
        if conhecida: soma(p, acima, w)
        else:
          if acum != nil: soma(p, acum, w)
          acum = p
          pendLinha[pend] = p
          pendFaixa[pend] = fx.res[fx.n - 1]
          inc pend
      else:
        let k = fx.n
        fx.res[k] = p
        fx.media[k] = if f == 3: 255 else: 0
        if f == 3: fx.temMedia = true
        if conhecida:
          fx.topo[k] = acima
          fx.segue[k] = 0
          if k > 0: fx.temTopo = true
        else:
          fx.segue[k] = 255
          if acum != nil:
            fx.topo[k] = acum
            fx.temTopo = true
          else: fx.topo[k] = nula
        conhecida = false
        acum = nil
        inc fx.n
      acima = p
      inc vistas
    if fx.n == 32 or lidas == h and vistas == h or
       vistas == lidas and lidas - prontas == Cap - 1:
      resolve(base, nula, compl, w, pend)
      pend = 0
      acum = nil
      conhecida = true
      let n = vistas - prontas
      for i in 0 ..< n: vecSet(i, linha(prontas + i), w)
      vecWrite(n, n * w)
      prontas = vistas
  release(mem, total)
