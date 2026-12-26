## Operação 5: distância Manhattan à fonte (pixel zero) mais próxima, até 255.
##
## 1. Cada linha recebe a distância horizontal h à fonte da própria linha.
## 2. Descida: d[y] = min(h[y], d[y-1]+1).
## 3. Subida:  d[y] = min(d[y], d[y+1]+1).
## Como o resultado satura em 255, a subida só depende das 254 linhas seguintes.
## A imagem é processada em blocos de 32 linhas; de cada bloco futuro basta um
## resumo P[x] = min(d[y][x] + (y - início)), de modo que cada linha sofre uma
## única subida e só nove blocos ficam em memória.
import simd, sysio, transpor

{.push raises: [].}

const
  B = 32
  Adiante = 8        # blocos futuros a menos de 255 linhas
  S = 2048 + 128     # distância fixa entre linhas

var
  passos {.noinit.}: array[B, V]
  mascaras {.noinit.}: array[34, uint64]
  futuros {.noinit.}: array[Adiante, P]     # resumos dos blocos seguintes

proc esparsa(row: P, w: int, tab: P) =
  ## h de uma linha com poucas fontes: preenche os intervalos entre elas.
  ## tab[i] = min(|i|, 255).
  let z = zero()
  let palavras = (w + 63) shr 6
  let m32 = cast[ptr UncheckedArray[cint]](addr mascaras)
  block:
    var i = 0
    while i < 2 * palavras:
      m32[i] = maskb(eqb(z, ld(row +! i * 32)))
      m32[i + 1] = maskb(eqb(z, ld(row +! (i * 32 + 32))))
      m32[i + 2] = maskb(eqb(z, ld(row +! (i * 32 + 64))))
      m32[i + 3] = maskb(eqb(z, ld(row +! (i * 32 + 96))))
      i += 4
  if (w and 63) != 0:
    mascaras[palavras - 1] = mascaras[palavras - 1] and ((1'u64 shl (w and 63)) - 1)
  mascaras[palavras] = high(uint64)                      # sentinela
  var i = 0
  while mascaras[i] == 0: inc i
  if i == palavras:
    let ff = bset(255)
    var x = 0
    while x < w:
      st(row +! x, ff)
      st(row +! (x + 32), ff)
      st(row +! (x + 64), ff)
      st(row +! (x + 96), ff)
      x += 128
    return
  var x = 0
  var sobe = tab +! 255
  template preenche(e: int, desce: P) =
    template um(o: int) =
      st(row +! (x + o), minub(ld(sobe +! (x + o)), ld(desce +! (x + o))))
    while x + 32 < e:
      um(0); um(32)
      x += 64
    if x < e: um(0)
  while i < palavras:
    var m = mascaras[i]
    let origem = i * 64
    while true:
      let q = origem + int(ctz64(m))
      let desce = tab +! -q
      preenche(q, desce)
      x = q
      sobe = desce
      m = blsr64(m)
      if m == 0: break
    inc i
    while mascaras[i] == 0: inc i
  let desce = tab +! -(w + 255)
  preenche(w, desce)

proc densa(rows: P, w: int, tmp: P) =
  ## h de 32 linhas de uma vez, com uma faixa vetorial por linha.
  var ix {.noinit.}: Indices
  for k in 0 ..< 32: ix.define(k, k * S)
  let i0 = ld(addr ix[0])
  let i1 = ld(addr ix[1])
  let i2 = ld(addr ix[2])
  let i3 = ld(addr ix[3])
  let sh = porColuna()
  let one = bset(1)
  let z = zero()
  var d = bset(255)
  var x = 0
  while x < w:
    coluna4(rows +! x, i0, i1, i2, i3, sh, v0, v1, v2, v3)
    template passo(j: int, v: V) =
      d = andnot(eqb(v, z), addub(d, one))
      st(tmp +! (x + j) * 32, d)
    passo(0, v0); passo(1, v1); passo(2, v2); passo(3, v3)
    x += 4
  let ff = bset(255)
  for i in w ..< w + 32: st(tmp +! i * 32, ff)
  var q {.noinit.}: Quadro
  var u = ff
  x = (w - 1) and not 31
  while x >= 0:
    let t = tmp +! x * 32
    template quatro(g: int) =
      block:
        template volta(j: int): V =
          u = minub(addub(u, one), ld(t +! (g * 4 + j) * 32))
          u
        let d3 = volta(3)
        let d2 = volta(2)
        let d1 = volta(1)
        let d0 = volta(0)
        guarda4(q, g, d0, d1, d2, d3)
    quatro(7); quatro(6); quatro(5); quatro(4)
    quatro(3); quatro(2); quatro(1); quatro(0)
    let o = rows +! x
    template put(k: int, v: V) = st(o +! k * S, v)
    linhas(q, 0, put)
    linhas(q, 1, put)
    linhas(q, 2, put)
    linhas(q, 3, put)
    x -= 32

template faixas4(f: untyped) =
  f(0); f(1); f(2); f(3)

proc descida(linhas: P, w, n: int, anterior, resumo: P) =
  ## Descida em colunas de 128 pixels; também calcula o resumo P do bloco.
  let um = bset(1)
  var a, p: array[4, V]
  var x = 0
  while x < w:
    template abre(k: static int) =
      a[k] = ld(anterior +! (x + 32 * k))
      p[k] = bset(255)
    faixas4(abre)
    var l = linhas +! x
    var i = 0
    template linha(j: static int) =
      block:
        let c = ld(addr passos[i + j])
        template faixa(k: static int) =
          a[k] = minub(addub(a[k], um), ld(l +! (j * S + 32 * k)))
          st(l +! (j * S + 32 * k), a[k])
          p[k] = minub(p[k], addub(a[k], c))
        faixas4(faixa)
    while i + 8 <= n:
      linha(0); linha(1); linha(2); linha(3)
      linha(4); linha(5); linha(6); linha(7)
      l = l +! 8 * S
      i += 8
    while i < n:
      linha(0)
      l = l +! S
      inc i
    template fecha(k: static int) = st(resumo +! (x + 32 * k), p[k])
    faixas4(fecha)
    x += 128

proc subida(linhas: P, w, n, nf: int) =
  let um = bset(1)
  let salto = bset(B)
  var a: array[4, V]
  var x = 0
  while x < w:
    template abre(k: static int) = a[k] = bset(255)
    faixas4(abre)
    for j in countdown(nf - 1, 0):
      let f = futuros[j] +! x
      template junta(k: static int) = a[k] = minub(addub(a[k], salto), ld(f +! 32 * k))
      faixas4(junta)
    var l = linhas +! ((n - 1) * S + x)
    var i = n
    template linha(j: static int) =
      block:
        template faixa(k: static int) =
          a[k] = minub(addub(a[k], um), ld(l +! (32 * k - j * S)))
          st(l +! (32 * k - j * S), a[k])
        faixas4(faixa)
    while i >= 8:
      linha(0); linha(1); linha(2); linha(3)
      linha(4); linha(5); linha(6); linha(7)
      l = l +! -8 * S
      i -= 8
    while i > 0:
      linha(0)
      l = l +! -S
      dec i
    x += 128

proc distancia*(w, h: int) =
  let blocos = (h + B - 1) div B
  let nb = min(blocos, Adiante + 1)
  let meia = w + 256 + 128
  let total = nb * B * S + (nb + 1) * S + (w + 32) * 32 + 2 * meia + 64
  let mem = allocZ(total)
  let resumo = mem +! nb * B * S
  let inicio = resumo +! nb * S
  let tmp = inicio +! S
  let tab = tmp +! ((w + 32) * 32 + meia)
  let ff = bset(255)
  block:
    var x = 0
    while x < S:
      st(inicio +! x, ff)
      x += 32
    x = -meia
    while x < meia:
      st(tab +! x, ff)
      x += 32
    for i in 0 .. 255:
      tab[i] = uint8(i)
      (tab +! -i)[0] = uint8(i)
    for i in 0 ..< B: st(addr passos[i], bset(i))

  template bloco(k: int): P = mem +! (k mod nb) * B * S
  template linhasDe(k: int): int = min(B, h - k * B)

  template emite(kk: int) =
    block:
      let k = kk
      let f = min(Adiante, blocos - 1 - k)
      for j in 0 ..< f: futuros[j] = resumo +! ((k + 1 + j) mod nb) * S
      let n = linhasDe(k)
      subida(bloco(k), w, n, f)
      writeRows(bloco(k), S, w, n)

  var prev = inicio
  for k in 0 ..< blocos:
    let n = linhasDe(k)
    let p = bloco(k)
    readRows(p, S, w, n)
    # amostra de duas linhas para estimar a densidade de fontes do bloco
    var c = 0
    var x = 0
    let z = zero()
    let meio = p +! (n shr 1) * S
    while x < w - 31:
      let m = uint64(cast[uint32](maskb(eqb(z, ld(p +! x))))) or
              uint64(cast[uint32](maskb(eqb(z, ld(meio +! x))))) shl 32
      c += int(popcnt64(m))
      x += 32
    if n >= 8 and c * 52 > w: densa(p, w, tmp)
    else:
      for i in 0 ..< n: esparsa(p +! i * S, w, tab)
    descida(p, w, n, prev, resumo +! (k mod nb) * S)
    prev = p +! (n - 1) * S
    if k >= Adiante: emite(k - Adiante)
  for k in max(0, blocos - Adiante) ..< blocos: emite(k)
  release(mem, total)
