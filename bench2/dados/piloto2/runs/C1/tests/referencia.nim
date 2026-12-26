## Referência deliberadamente direta (sem vetores nem streaming) para os testes.
let e = stdin.readAll()
var p = 0
proc b(): int =
  result = int(e[p]); inc p
var s = ""
while p < e.len:
  let op = b()
  let r = b()
  let w = b() + 256 * b()
  let h = b() + 256 * b()
  var img = newSeq[int](w * h)
  if op == 1:
    for y in 0 ..< h:
      let f = b()
      for x in 0 ..< w:
        let a = if x > 0: img[y*w + x - 1] else: 0
        let c = if y > 0: img[(y-1)*w + x] else: 0
        let d = if x > 0 and y > 0: img[(y-1)*w + x - 1] else: 0
        var pr = 0
        case f
        of 1: pr = a
        of 2: pr = c
        of 3: pr = (a + c) div 2
        of 4:
          let t = a + c - d
          let (da, dc, dd) = (abs(t - a), abs(t - c), abs(t - d))
          pr = if da <= dc and da <= dd: a elif dc <= dd: c else: d
        else: discard
        img[y*w + x] = (b() + pr) and 255
    for v in img: s.add char(v)
    continue
  for i in 0 ..< w*h: img[i] = b()
  case op
  of 2, 4:
    # colunas primeiro, depois linhas; tudo recortado
    var sm, mx, mn = newSeq[int](w * h)
    for y in 0 ..< h:
      let (y0, y1) = (max(0, y - r), min(h - 1, y + r))
      for x in 0 ..< w: mn[y*w + x] = 255
      for v in y0 .. y1:
        for x in 0 ..< w:
          let q = img[v*w + x]
          let i = y*w + x
          if op == 2: sm[i] += q
          else:
            mx[i] = max(mx[i], q)
            mn[i] = min(mn[i], q)
    for y in 0 ..< h:
      let nl = min(h - 1, y + r) - max(0, y - r) + 1
      for x in 0 ..< w:
        let (x0, x1) = (max(0, x - r), min(w - 1, x + r))
        var (t, a, z) = (0, 0, 255)
        for u in x0 .. x1:
          let i = y*w + u
          if op == 2: t += sm[i]
          else:
            a = max(a, mx[i])
            z = min(z, mn[i])
        let n = nl * (x1 - x0 + 1)
        s.add char(if op == 2: (2*t + n) div (2*n) else: a - z)
  of 3:
    proc g(x, y: int): int = img[clamp(y, 0, h-1)*w + clamp(x, 0, w-1)]
    for y in 0 ..< h:
      for x in 0 ..< w:
        let gx = g(x+1,y-1) + 2*g(x+1,y) + g(x+1,y+1) - g(x-1,y-1) - 2*g(x-1,y) - g(x-1,y+1)
        let gy = g(x-1,y+1) + 2*g(x,y+1) + g(x+1,y+1) - g(x-1,y-1) - 2*g(x,y-1) - g(x+1,y-1)
        s.add char(min(255, abs(gx) + abs(gy)))
  of 5:
    # busca em largura a partir de todas as fontes
    var d = newSeq[int](w * h)
    var fila: seq[int]
    for i in 0 ..< w*h:
      d[i] = 1000000
      if img[i] == 0:
        d[i] = 0
        fila.add i
    var k = 0
    while k < fila.len:
      let i = fila[k]
      inc k
      let (x, y) = (i mod w, i div w)
      template visita(c: bool, j: int) =
        if c and d[j] > d[i] + 1:
          d[j] = d[i] + 1
          fila.add j
      visita(x > 0, i - 1)
      visita(x < w - 1, i + 1)
      visita(y > 0, i - w)
      visita(y < h - 1, i + w)
    for v in d: s.add char(min(v, 255))
  else: quit(2)
stdout.write s
