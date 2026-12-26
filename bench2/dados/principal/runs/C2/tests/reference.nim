## Implementação ingênua, direto do enunciado, usada só como oráculo dos testes.
import streams

let inp = newFileStream(stdin)
let outp = newFileStream(stdout)

proc main() =
  while not inp.atEnd:
    let op = inp.readUint8.int
    let r = inp.readUint8.int
    let W = inp.readUint16.int
    let H = inp.readUint16.int
    var o = newSeq[uint8](W * H)
    if op == 1:
      for y in 0 ..< H:
        let f = inp.readUint8.int
        for x in 0 ..< W:
          let v = inp.readUint8.int
          let a = if x > 0: o[y*W+x-1].int else: 0
          let b = if y > 0: o[(y-1)*W+x].int else: 0
          let c = if x > 0 and y > 0: o[(y-1)*W+x-1].int else: 0
          var p = 0
          case f
          of 0: p = 0
          of 1: p = a
          of 2: p = b
          of 3: p = (a + b) div 2
          of 4:
            let q = a + b - c
            p = a
            if abs(q - b) < abs(q - p): p = b
            if abs(q - c) < abs(q - p): p = c
          else: quit(2)
          o[y*W+x] = uint8((v + p) and 255)
    else:
      var s = newSeq[uint8](W * H)
      doAssert inp.readData(addr s[0], W*H) == W*H
      case op
      of 2:
        # Imagem integral.
        var t = newSeq[int]((W+1)*(H+1))
        for y in 0 ..< H:
          for x in 0 ..< W:
            t[(y+1)*(W+1)+x+1] = s[y*W+x].int + t[y*(W+1)+x+1] + t[(y+1)*(W+1)+x] - t[y*(W+1)+x]
        for y in 0 ..< H:
          let y0 = max(0, y-r)
          let y1 = min(H, y+r+1)
          for x in 0 ..< W:
            let x0 = max(0, x-r)
            let x1 = min(W, x+r+1)
            let n = (x1-x0)*(y1-y0)
            let sum = t[y1*(W+1)+x1] - t[y0*(W+1)+x1] - t[y1*(W+1)+x0] + t[y0*(W+1)+x0]
            o[y*W+x] = uint8((2*sum + n) div (2*n))
      of 3:
        proc g(x, y: int): int = s[clamp(y, 0, H-1)*W + clamp(x, 0, W-1)].int
        for y in 0 ..< H:
          for x in 0 ..< W:
            let gx = g(x+1,y-1)+2*g(x+1,y)+g(x+1,y+1)-g(x-1,y-1)-2*g(x-1,y)-g(x-1,y+1)
            let gy = g(x-1,y+1)+2*g(x,y+1)+g(x+1,y+1)-g(x-1,y-1)-2*g(x,y-1)-g(x+1,y-1)
            o[y*W+x] = uint8(min(255, abs(gx)+abs(gy)))
      of 4:
        # Mínimo e máximo por linha, depois por coluna, sem atalhos.
        var lo = newSeq[uint8](W*H)
        var hi = newSeq[uint8](W*H)
        for y in 0 ..< H:
          for x in 0 ..< W:
            var a = 255'u8
            var b = 0'u8
            for u in max(0,x-r) .. min(W-1,x+r):
              a = min(a, s[y*W+u])
              b = max(b, s[y*W+u])
            lo[y*W+x] = a
            hi[y*W+x] = b
        for y in 0 ..< H:
          for x in 0 ..< W:
            var a = 255'u8
            var b = 0'u8
            for v in max(0,y-r) .. min(H-1,y+r):
              a = min(a, lo[v*W+x])
              b = max(b, hi[v*W+x])
            o[y*W+x] = b - a
      of 5:
        # Busca em largura a partir das fontes.
        var d = newSeq[int](W*H)
        var q: seq[int]
        for i in 0 ..< W*H:
          d[i] = if s[i] == 0: 0 else: -1
          if s[i] == 0: q.add i
        var k = 0
        while k < q.len:
          let i = q[k]
          inc k
          let x = i mod W
          template go(j: int) =
            if d[j] < 0:
              d[j] = d[i] + 1
              q.add j
          if x > 0: go(i-1)
          if x < W-1: go(i+1)
          if i >= W: go(i-W)
          if i + W < W*H: go(i+W)
        for i in 0 ..< W*H: o[i] = if d[i] < 0 or d[i] > 255: 255'u8 else: uint8(d[i])
      else: quit(2)
    outp.writeData(addr o[0], W*H)
  outp.flush()

main()
