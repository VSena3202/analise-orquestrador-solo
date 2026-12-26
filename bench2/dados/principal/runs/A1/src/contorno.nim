## Operação 3: Sobel |Gx|+|Gy| saturado, borda replicada.
##
## |Gx|+|Gy| = max(|Gx+Gy|, |Gx-Gy|). Com z(y)[x] = soma do bloco 2x2 cujo canto
## superior esquerdo é (x,y), vale
##   Gx+Gy = 2*(z(y)[x] - z(y-1)[x-1])   e   Gx-Gy = 2*(z(y-1)[x] - z(y)[x-1]).
## Cada bloco de 32 colunas é mantido em duas metades de 16 bits, uma com as
## colunas pares e outra com as ímpares; assim z[x-1] de uma metade está na outra.
import simd, sysio

{.push raises: [].}

const
  Grupo = 16                           # linhas lidas por vez (múltiplo de 4)
  Passo = 2048 + 80                    # distância fixa entre linhas
  Vagas = Grupo + 4
  Saidas = Vagas * Passo               # da linha de entrada i à de saída i
  # Vetores de linha, em deslocamentos fixos a partir de uma única base.
  GE = 0                               # g da última linha, colunas pares
  GO = Passo                           # idem, ímpares
  ZE = 2 * Passo                       # z da última linha, colunas pares
  Z0 = 3 * Passo                       # z da última linha, ímpares (Z0 ou Z4)
  Z1 = 4 * Passo                       # z das linhas intermediárias, ímpares
  Z2 = 5 * Passo
  Z3 = 6 * Passo
  Z4 = 7 * Passo
  Vetores = 8 * Passo

template put16(p: P, v: uint16) = cast[ptr uint16](p)[] = v

proc primeira(p, t: P, w: int) =
  ## Linha 0 e a linha -1 replicada: g(0) e z(-1) = 2*g(0).
  let um = bset(1)
  let a = uint16(p[0])
  put16(t +! (GO - 2), 2 * a)
  put16(t +! (Z0 - 2), 4 * a)
  var x = 0
  while x < w:
    let e = maddub(ld(p +! x), um)
    let o = maddub(ld(p +! (x + 1)), um)
    st(t +! (x + GE), e); st(t +! (x + GO), o)
    st(t +! (x + ZE), addw(e, e)); st(t +! (x + Z0), addw(o, o))
    x += 32

proc quatro(p0, t0: P, w: int, za, zb: static int) =
  ## p0: quatro linhas seguintes às acumuladas; produz quatro em p0 + Saidas.
  ## Entre linhas do grupo, g e z passam em registradores.
  let um = bset(1)
  let ordem = setr(0x09010800, 0x0B030A02, 0x0D050C04, 0x0F070E06,
                   0x09010800, 0x0B030A02, 0x0D050C04, 0x0F070E06)
  var p = p0
  var t = t0
  template coluna(z: int, soma: uint16) = put16(t +! (z - 2), soma)   # z[-1]
  let a = [uint16(p[0]), uint16(p[Passo]), uint16(p[2 * Passo]), uint16(p[3 * Passo])]
  coluna(Z1, cast[ptr uint16](t +! (GO - 2))[] + 2 * a[0])
  coluna(Z2, 2 * (a[0] + a[1]))
  coluna(Z3, 2 * (a[1] + a[2]))
  coluna(zb, 2 * (a[2] + a[3]))
  coluna(GO, 2 * a[3])

  template bloco(x: int) =
    block:
      var ge = ld(t +! (x + GE))
      var go = ld(t +! (x + GO))
      var ze = ld(t +! (x + ZE))
      var zo = ld(t +! (x + za))
      template linha(j, antes, depois: static int) =
        block:
          let e = maddub(ld(p +! (x + j * Passo)), um)
          let o = maddub(ld(p +! (x + j * Passo + 1)), um)
          let ne = addw(ge, e)
          let no = addw(go, o)
          st(t +! (x + depois), no)
          let ae = subw(ne, ld(t +! (x + antes - 2)))
          let be = subw(ze, ld(t +! (x + depois - 2)))
          let ao = subw(no, ze)
          let bo = subw(ne, zo)
          let m = packusw(maxw(absw(ae), absw(be)), maxw(absw(ao), absw(bo)))
          st(p +! (x + Saidas + j * Passo), shufb(addub(m, m), ordem))
          ge = e
          go = o
          ze = ne
          zo = no
      linha(0, za, Z1)
      linha(1, Z1, Z2)
      linha(2, Z2, Z3)
      linha(3, Z3, zb)
      st(t +! (x + GE), ge)
      st(t +! (x + GO), go)
      st(t +! (x + ZE), ze)

  let fim = p +! w
  while p <% fim +! -96:
    bloco(0); bloco(32); bloco(64); bloco(96)
    p = p +! 128
    t = t +! 128
  while p <% fim:
    bloco(0)
    p = p +! 32
    t = t +! 32

proc contorno*(w, h: int) =
  const Total = 2 * Saidas + Vetores + 32
  let mem = allocZ(Total)
  let src = mem +! 1
  let t = src +! (2 * Saidas + 15)

  template margens(i: int) =
    let p = src +! i * Passo
    let a = p[0]
    let b = p[w - 1]
    (p +! -1)[0] = a
    p[w] = b

  template repete(de, para: int) =
    ## Linha H replicada (inclui as margens laterais).
    var x = -1
    while x <= w:
      st(src +! (para * Passo + x), ld(src +! (de * Passo + x)))
      x += 32

  if not readFull(src, w): fail()
  margens(0)
  primeira(src, t, w)
  var lidas = 1
  var ultima = 0
  var troca = false
  while true:
    let n = min(Grupo, h - lidas)
    if n > 0:
      readRows(src, Passo, w, n)
      for k in 0 ..< n: margens(k)
      ultima = n - 1
    lidas += n
    var prontas = n
    if lidas == h:
      # A saída H-1 usa a linha H replicada; até completar o grupo de quatro,
      # as demais cópias só alimentam saídas descartadas.
      inc prontas
      var i = n
      while i < prontas or (i and 3) != 0:
        repete(ultima, i)
        inc i
    var i = 0
    while i < prontas:
      let g = src +! i * Passo
      if troca: quatro(g, t, w, Z4, Z0)
      else: quatro(g, t, w, Z0, Z4)
      troca = not troca
      i += 4
    writeRows(src +! Saidas, Passo, w, prontas)
    if lidas == h: break
  release(mem, Total)
