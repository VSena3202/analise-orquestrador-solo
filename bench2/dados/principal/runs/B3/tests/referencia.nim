## Oraculo escalar de referencia do processador de quadros binarios.
## Escrito para clareza, nao para velocidade. Le quadros de stdin ate EOF
## e escreve W*H bytes por quadro em stdout. Cada quadro e processado inteiro.
##
## Operacoes:
##   1 filtros PNG (None, Sub, Up, Average, Paeth), ausente = 0
##   2 media da janela quadrada de raio r, recortada, floor((2S+N)/(2N))
##   3 Sobel min(255, |Gx|+|Gy|), borda replicada
##   4 maximo - minimo na mesma janela recortada
##   5 distancia de Manhattan ao pixel zero mais proximo, saturada em 255

import std/deques

type
  Imagem = seq[int]

proc falha(msg: string) =
  stderr.writeLine("referencia: " & msg)
  quit(1)

proc cl(v, lo, hi: int): int =
  result = max(lo, min(hi, v))

proc paeth(a, b, c: int): int =
  let p = a + b - c
  let pa = abs(p - a)
  let pb = abs(p - b)
  let pc = abs(p - c)
  if pa <= pb and pa <= pc:
    result = a
  elif pb <= pc:
    result = b
  else:
    result = c

proc desfazerPng(w, h: int, corpo: string): Imagem =
  ## corpo: h linhas de (1 byte de filtro + w residuos).
  result = newSeq[int](w * h)
  var pos = 0
  for y in 0 ..< h:
    let f = ord(corpo[pos])
    inc pos
    for x in 0 ..< w:
      let res = ord(corpo[pos + x])
      let a = if x > 0: result[y * w + x - 1] else: 0
      let b = if y > 0: result[(y - 1) * w + x] else: 0
      let c = if x > 0 and y > 0: result[(y - 1) * w + x - 1] else: 0
      var pred = 0
      case f
      of 0: pred = 0
      of 1: pred = a
      of 2: pred = b
      of 3: pred = (a + b) div 2
      of 4: pred = paeth(a, b, c)
      else: falha("filtro invalido: " & $f)
      result[y * w + x] = (res + pred) and 255
    pos += w

proc imagemDe(corpo: string): Imagem =
  result = newSeq[int](corpo.len)
  for i in 0 ..< corpo.len:
    result[i] = ord(corpo[i])

proc mediaJanela(w, h, r: int, img: Imagem): Imagem =
  ## Imagem integral com (h+1) x (w+1): I[y][x] = soma de img[0..y-1][0..x-1].
  let iw = w + 1
  var integ = newSeq[int]((h + 1) * iw)
  for y in 0 ..< h:
    for x in 0 ..< w:
      integ[(y + 1) * iw + x + 1] = img[y * w + x] + integ[y * iw + x + 1] +
                                    integ[(y + 1) * iw + x] - integ[y * iw + x]
  result = newSeq[int](w * h)
  for y in 0 ..< h:
    let y0 = max(0, y - r)
    let y1 = min(h - 1, y + r)
    for x in 0 ..< w:
      let x0 = max(0, x - r)
      let x1 = min(w - 1, x + r)
      let s = integ[(y1 + 1) * iw + x1 + 1] - integ[y0 * iw + x1 + 1] -
              integ[(y1 + 1) * iw + x0] + integ[y0 * iw + x0]
      let n = (x1 - x0 + 1) * (y1 - y0 + 1)
      result[y * w + x] = (2 * s + n) div (2 * n)

proc sobel(w, h: int, img: Imagem): Imagem =
  proc px(x, y: int): int =
    img[cl(y, 0, h - 1) * w + cl(x, 0, w - 1)]
  result = newSeq[int](w * h)
  for y in 0 ..< h:
    for x in 0 ..< w:
      let gx = (px(x + 1, y - 1) + 2 * px(x + 1, y) + px(x + 1, y + 1)) -
               (px(x - 1, y - 1) + 2 * px(x - 1, y) + px(x - 1, y + 1))
      let gy = (px(x - 1, y + 1) + 2 * px(x, y + 1) + px(x + 1, y + 1)) -
               (px(x - 1, y - 1) + 2 * px(x, y - 1) + px(x + 1, y - 1))
      result[y * w + x] = min(255, abs(gx) + abs(gy))

proc extremo1d(v: seq[int], r: int, maior: bool): seq[int] =
  ## Maximo (ou minimo) de v[max(0, i-r) .. min(n-1, i+r)] para cada i.
  ## Deque monotonico: O(n) independente de r.
  let n = v.len
  result = newSeq[int](n)
  var fila = initDeque[int]()
  var prox = 0
  for i in 0 ..< n:
    let hi = min(n - 1, i + r)
    while prox <= hi:
      while fila.len > 0:
        let ult = v[fila.peekLast()]
        if (maior and ult <= v[prox]) or (not maior and ult >= v[prox]):
          discard fila.popLast()
        else:
          break
      fila.addLast(prox)
      inc prox
    while fila.peekFirst() < i - r:
      discard fila.popFirst()
    result[i] = v[fila.peekFirst()]

proc maxMin(w, h, r: int, img: Imagem): Imagem =
  ## A janela retangular recortada e produto de janelas 1D: max/min nas
  ## linhas e depois nas colunas dos resultados parciais.
  var hmax = newSeq[int](w * h)
  var hmin = newSeq[int](w * h)
  for y in 0 ..< h:
    let linha = img[y * w ..< (y + 1) * w]
    let mx = extremo1d(linha, r, true)
    let mn = extremo1d(linha, r, false)
    for x in 0 ..< w:
      hmax[y * w + x] = mx[x]
      hmin[y * w + x] = mn[x]
  result = newSeq[int](w * h)
  for x in 0 ..< w:
    var colMax = newSeq[int](h)
    var colMin = newSeq[int](h)
    for y in 0 ..< h:
      colMax[y] = hmax[y * w + x]
      colMin[y] = hmin[y * w + x]
    let vmx = extremo1d(colMax, r, true)
    let vmn = extremo1d(colMin, r, false)
    for y in 0 ..< h:
      result[y * w + x] = vmx[y] - vmn[y]

proc distancia(w, h: int, img: Imagem): Imagem =
  ## Manhattan por duas passadas classicas: a frente (esquerda, cima) e a tras
  ## (direita, baixo). Sem zeros, tudo fica em inf e sai como 255.
  const inf = 1 shl 30
  var d = newSeq[int](w * h)
  for i in 0 ..< w * h:
    d[i] = if img[i] == 0: 0 else: inf
  for y in 0 ..< h:
    for x in 0 ..< w:
      let i = y * w + x
      if y > 0:
        d[i] = min(d[i], d[i - w] + 1)
      if x > 0:
        d[i] = min(d[i], d[i - 1] + 1)
  for y in countdown(h - 1, 0):
    for x in countdown(w - 1, 0):
      let i = y * w + x
      if y < h - 1:
        d[i] = min(d[i], d[i + w] + 1)
      if x < w - 1:
        d[i] = min(d[i], d[i + 1] + 1)
  result = newSeq[int](w * h)
  for i in 0 ..< w * h:
    result[i] = min(255, d[i])

proc processa(op, r, w, h: int, corpo: string): string =
  let res: Imagem =
    case op
    of 1: desfazerPng(w, h, corpo)
    of 2: mediaJanela(w, h, r, imagemDe(corpo))
    of 3: sobel(w, h, imagemDe(corpo))
    of 4: maxMin(w, h, r, imagemDe(corpo))
    else: distancia(w, h, imagemDe(corpo))
  result = newString(w * h)
  for i in 0 ..< w * h:
    result[i] = chr(res[i])

proc u16(s: string, i: int): int =
  result = ord(s[i]) or (ord(s[i + 1]) shl 8)

proc main() =
  let entrada = stdin.readAll()
  var pos = 0
  while pos < entrada.len:
    if entrada.len - pos < 6:
      falha("cabecalho truncado")
    let op = ord(entrada[pos])
    let r = ord(entrada[pos + 1])
    let w = u16(entrada, pos + 2)
    let h = u16(entrada, pos + 4)
    pos += 6
    if op notin 1..5:
      falha("op invalida: " & $op)
    if w < 1 or w > 2048 or h < 1 or h > 2048:
      falha("dimensao invalida: " & $w & "x" & $h)
    if op in [2, 4]:
      if r > 63:
        falha("raio invalido: " & $r)
    elif r != 0:
      falha("r deve ser 0 na op " & $op)
    let tam = if op == 1: h * (w + 1) else: w * h
    if entrada.len - pos < tam:
      falha("corpo truncado")
    let corpo = entrada[pos ..< pos + tam]
    pos += tam
    stdout.write(processa(op, r, w, h, corpo))
  stdout.flushFile()

main()
