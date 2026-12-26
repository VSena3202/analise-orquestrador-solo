## Operação 4: máximo menos mínimo na janela (2r+1)x(2r+1) recortada.
##
## Vertical: van Herk/Gil-Werman em blocos de 2r+1 linhas (prefixo corrente e
## sufixos do bloco anterior), custo por pixel independente de r. Para r <= 2 é
## mais barato combinar as linhas diretamente.
## Horizontal: M[2n][x] = max(M[n][x], M[n][x-n]); a janela final é coberta por
## dois ou três segmentos sobrepostos de mesmo comprimento.
## Fora da imagem usam-se os neutros: 0 para o máximo e 255 para o mínimo.
import simd, sysio, saida

{.push raises: [].}

const
  Lote = 8                      # linhas lidas por vez
  Marg = 64                     # neutros à esquerda de cada vetor
  Nivel = Marg + 2048 + 63 + 65
  # Vetores de linha em posições fixas a partir de uma base.
  VMax = 0                      # níveis 0..6 do máximo
  VMin = 7 * Nivel              # níveis 0..6 do mínimo
  PMax = 14 * Nivel             # prefixos correntes
  PMin = 15 * Nivel
  Trab = 16 * Nivel

proc vertical(w: int, e0, raw0, sMax0, sMin0: P, hasRaw, hasSuf: static bool) =
  var e = e0
  var raw = raw0
  var sMax = sMax0
  var sMin = sMin0
  template bloco(x: int) =
    block:
      var a = ld(e +! (x + PMax))
      var b = ld(e +! (x + PMin))
      when hasRaw:
        let v = ld(raw +! x)
        a = maxub(v, a)
        b = minub(v, b)
        st(e +! (x + PMax), a)
        st(e +! (x + PMin), b)
      when hasSuf:
        a = maxub(a, ld(sMax +! x))
        b = minub(b, ld(sMin +! x))
      st(e +! (x + VMax), a)
      st(e +! (x + VMin), b)
  template anda(c: int) =
    e = e +! c
    when hasRaw: raw = raw +! c
    when hasSuf:
      sMax = sMax +! c
      sMin = sMin +! c
  let fim = e0 +! w
  while e <% fim +! -96:
    bloco(0); bloco(32); bloco(64); bloco(96)
    anda(128)
  while e <% fim:
    bloco(0)
    anda(32)

proc direto(w: int, e0, a0, b0, c0, d0, f0: P, cinco: static bool) =
  ## Máximo e mínimo de três ou cinco linhas (repetidas onde houver recorte).
  var (e, a, b, c) = (e0, a0, b0, c0)
  when cinco:
    var d = d0
    var f = f0
  template bloco(x: int) =
    block:
      let v = ld(a +! x)
      var p = maxub(maxub(v, ld(b +! x)), ld(c +! x))
      var q = minub(minub(v, ld(b +! x)), ld(c +! x))
      when cinco:
        p = maxub(maxub(p, ld(d +! x)), ld(f +! x))
        q = minub(minub(q, ld(d +! x)), ld(f +! x))
      st(e +! (x + VMax), p)
      st(e +! (x + VMin), q)
  template anda(n: int) =
    e = e +! n
    a = a +! n
    b = b +! n
    c = c +! n
    when cinco:
      d = d +! n
      f = f +! n
  let fim = e0 +! w
  while e <% fim +! -96:
    bloco(0); bloco(32); bloco(64); bloco(96)
    anda(128)
  while e <% fim:
    bloco(0)
    anda(32)

proc horizontal(w, r: int, e0, dst: P, k: static int, tres: static bool) =
  when k > 0:
    var e = e0
    template sobe(a, b: var V, x: int, j: static int) =
      when j < k:
        when j > 0:
          st(e +! (x + VMax + j * Nivel), a)
          st(e +! (x + VMin + j * Nivel), b)
        a = maxub(a, ld(e +! (x + VMax + j * Nivel - (1 shl j))))
        b = minub(b, ld(e +! (x + VMin + j * Nivel - (1 shl j))))
    template bloco(x: int) =
      block:
        var a = ld(e +! (x + VMax))
        var b = ld(e +! (x + VMin))
        sobe(a, b, x, 0); sobe(a, b, x, 1); sobe(a, b, x, 2)
        sobe(a, b, x, 3); sobe(a, b, x, 4); sobe(a, b, x, 5)
        st(e +! (x + VMax + k * Nivel), a)
        st(e +! (x + VMin + k * Nivel), b)
    let fimE = e0 +! (w + r)
    while e <% fimE +! -96:
      bloco(0); bloco(32); bloco(64); bloco(96)
      e = e +! 128
    while e <% fimE:
      bloco(0)
      e = e +! 32
  const L = 1 shl k
  var p = e0 +! (k * Nivel + r)              # segmento que termina em x + r
  var q = e0 +! (k * Nivel - r + L - 1)      # segmento que começa em x - r
  var d = dst
  template final(x: int) =
    block:
      var a = maxub(ld(p +! (x + VMax)), ld(q +! (x + VMax)))
      var b = minub(ld(p +! (x + VMin)), ld(q +! (x + VMin)))
      when tres:
        a = maxub(a, ld(p +! (x + VMax - L)))
        b = minub(b, ld(p +! (x + VMin - L)))
      st(d +! x, subb(a, b))
  let fim = dst +! w
  while d <% fim +! -96:
    final(0); final(32); final(64); final(96)
    p = p +! 128
    q = q +! 128
    d = d +! 128
  while d <% fim:
    final(0)
    p = p +! 32
    q = q +! 32
    d = d +! 32

proc acumula(w, s: int, lin0, max0, minAnt0: P, n: static int, primeira: static bool) =
  ## Sufixos de n linhas contíguas, de lin para trás; a linha seguinte já está
  ## acumulada em max + s e minAnt, exceto na última do bloco (primeira = true).
  var lin = lin0
  var mx = max0
  var ant = minAnt0
  template uma(a, b: var V, d: int) =
    let v = ld(lin +! (d))
    a = maxub(a, v)
    b = minub(b, v)
    st(mx +! (d), a)
    st(lin +! (d), b)
  template bloco(x: int) =
    block:
      when primeira:
        st(mx +! x, ld(lin +! x))       # o mínimo já está no lugar
      else:
        var a = ld(mx +! (x + s))
        var b = ld(ant +! x)
        uma(a, b, x)
        when n == 4:
          uma(a, b, x - s)
          uma(a, b, x - 2 * s)
          uma(a, b, x - 3 * s)
  let fim = lin0 +! w
  while lin <% fim +! -32:
    bloco(0); bloco(32)
    lin = lin +! 64
    mx = mx +! 64
    ant = ant +! 64
  if lin <% fim: bloco(0)

proc sufixos(w, s, lo, hi, ns, t0: int, anel, sMax: P) =
  ## Troca as linhas lo..hi do anel pelos mínimos de sufixo e grava os máximos.
  var ant = anel +! (hi mod ns) * s
  acumula(w, s, ant, sMax +! (hi - t0) * s, nil, 1, true)
  var t = hi - 1
  while t >= lo:
    let vaga = t mod ns
    let p = anel +! vaga * s
    let q = sMax +! (t - t0) * s
    if vaga >= 3 and t - lo >= 3:
      acumula(w, s, p, q, ant, 4, false)
      ant = p +! -3 * s
      t -= 4
    else:
      acumula(w, s, p, q, ant, 1, false)
      ant = p
      dec t

proc contraste*(w, h, r: int) =
  if r == 0:
    zeros(w, h)
    return
  let win = 2 * r + 1
  let s = w + 64
  let curta = r <= 2
  let ns = min(h, win + Lote)
  let nx = if curta: 0 else: min(h, win)
  let total = (ns + nx) * s + Trab + saidaBytes(w)
  let mem = allocZ(total)
  let anel = mem
  let sMax = anel +! ns * s
  let base = sMax +! nx * s
  let e = base +! Marg
  var o: Saida
  o.init(base +! Trab, w)
  let ff = bset(255)
  block:
    var i = -Marg
    while i < 7 * Nivel - Marg:
      st(e +! (i + VMin), ff)
      i += 32

  var k = 0
  while 3 shl k < win: inc k
  let tres = win > 2 shl k

  template linha(y: int): P = anel +! (y mod ns) * s
  template emite() =
    st(e +! (VMin + w), ff)              # colunas além da borda voltam ao neutro
    let d = o.row(w)
    template vai(kk: static int) =
      if tres: horizontal(w, r, e, d, kk, true)
      else: horizontal(w, r, e, d, kk, false)
    case k
    of 0: horizontal(w, r, e, d, 0, true)
    of 1: vai(1)
    of 2: vai(2)
    of 3: vai(3)
    of 4: vai(4)
    of 5: vai(5)
    else: vai(6)

  var lidas = 0
  template garante(y: int) =
    while lidas <= y:
      let c = min(min(Lote, h - lidas), ns - lidas mod ns)
      readRows(linha(lidas), s, w, c)
      lidas += c

  if curta:
    for y in 0 ..< h:
      let f = h - 1
      garante(min(y + r, f))
      let a = linha(y)
      let b = linha(max(y - 1, 0))
      let c = linha(min(y + 1, f))
      if r == 1: direto(w, e, a, b, c, nil, nil, false)
      else: direto(w, e, a, b, c, linha(max(y - 2, 0)), linha(min(y + 2, f)), true)
      emite()
  else:
    var i = 0
    var t0 = 0
    for t in 0 ..< h + r:
      if i == 0:
        var x = 0
        while x < w:
          st(e +! (x + PMax), zero())
          st(e +! (x + PMin), ff)
          x += 32
      if t < h: garante(t)
      let raw = linha(t)
      let j = t - win + 1
      if i != win - 1 and j >= 0 and j < h:
        let a = sMax +! (i + 1) * s
        let b = linha(j)
        if t < h: vertical(w, e, raw, a, b, true, true)
        else: vertical(w, e, raw, a, b, false, true)
      else:
        if t < h: vertical(w, e, raw, nil, nil, true, false)
        else: vertical(w, e, raw, nil, nil, false, false)
      if t >= r: emite()
      inc i
      if i == win:
        # o sufixo da primeira linha do bloco nunca é consultado
        if t0 + 1 < h: sufixos(w, s, t0 + 1, min(t, h - 1), ns, t0, anel, sMax)
        t0 += win
        i = 0
  o.flush()
  release(mem, total)
