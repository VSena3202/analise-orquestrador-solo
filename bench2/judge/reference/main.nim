# Referência independente. Empates para cima, Sobel com replicação.

proc decode(src: string, w,h: int): string =
  result = newString(w*h)
  for y in 0..<h:
    let f = ord(src[y*(w+1)])
    for x in 0..<w:
      let i = y*w+x
      let a = if x>0: ord(result[i-1]) else: 0
      let b = if y>0: ord(result[i-w]) else: 0
      let c = if x*y>0: ord(result[i-w-1]) else: 0
      var p = 0
      case f
      of 1: p = a
      of 2: p = b
      of 3: p = (a+b) div 2
      of 4:
        let da = abs(b-c)
        let db = abs(a-c)
        let dc = abs(a+b-2*c)
        p = if da<=db and da<=dc: a elif db<=dc: b else: c
      else: discard
      result[i] = char((ord(src[i+y+1])+p) and 255)

proc mean(src: string, w,h,r: int): string =
  result = newString(w*h)
  let stride = w+1
  var sums = newSeq[int32](stride*(h+1))
  for y in 0..<h:
    var row: int32
    for x in 0..<w:
      row += int32(ord(src[y*w+x]))
      let j = (y+1)*stride+x+1
      sums[j] = sums[j-stride]+row
  for y in 0..<h:
    let top = max(0,y-r)
    let bottom = min(h,y+r+1)
    for x in 0..<w:
      let left = max(0,x-r)
      let right = min(w,x+r+1)
      let area = (right-left)*(bottom-top)
      let s = sums[bottom*stride+right]-sums[bottom*stride+left]-
              sums[top*stride+right]+sums[top*stride+left]
      result[y*w+x] = char((s + area div 2) div area)

proc edges(src: string, w,h: int): string =
  result = newString(w*h)
  for y in 0..<h:
    for x in 0..<w:
      template pix(u,v:int):int =
        ord(src[clamp(y+v,0,h-1)*w+clamp(x+u,0,w-1)])
      let gx = pix(1,-1)+2*pix(1,0)+pix(1,1)-pix(-1,-1)-2*pix(-1,0)-pix(-1,1)
      let gy = pix(-1,1)+2*pix(0,1)+pix(1,1)-pix(-1,-1)-2*pix(0,-1)-pix(1,-1)
      result[y*w+x] = char(min(255,abs(gx)+abs(gy)))

proc contrast(src: string,w,h,r:int): string =
  # Duas passagens separáveis com filas monotônicas de índices.
  result = newString(w*h)
  var low,high: array[2048,int]
  var mn = newString(w*h)
  var mx = newString(w*h)
  template sweep(n,base,step:int,lo,hi,a,b:untyped) =
    block:
      var l,u,m,v,k: int
      for j in 0..<n:
        while k<=j+r and k<n:
          let ix = base+k*step
          while l<u and lo[base+low[u-1]*step]>=lo[ix]: dec u
          while m<v and hi[base+high[v-1]*step]<=hi[ix]: dec v
          low[u] = k
          high[v] = k
          inc u
          inc v
          inc k
        if low[l]<j-r: inc l
        if high[m]<j-r: inc m
        a[base+j*step] = lo[base+low[l]*step]
        b[base+j*step] = hi[base+high[m]*step]
  for y in 0..<h:
    sweep(w,y*w,1,src,src,mn,mx)
  var upper = newString(w*h)
  for x in 0..<w:
    sweep(h,x,w,mn,mx,result,upper)
  for i in 0..<w*h:
    result[i] = char(ord(upper[i])-ord(result[i]))

proc distance(src: string,w,h:int): string =
  result = newString(w*h)
  for i in 0..<w*h:
    var d = if src[i]=='\0': 0 else: 255
    if i mod w>0: d = min(d,ord(result[i-1])+1)
    if i>=w: d = min(d,ord(result[i-w])+1)
    result[i] = char(d)
  for i in countdown(w*h-1,0):
    var d = ord(result[i])
    if i mod w<w-1: d = min(d,ord(result[i+1])+1)
    if i+w<w*h: d = min(d,ord(result[i+w])+1)
    result[i] = char(d)

proc main() =
  var hdr: array[6,byte]
  while stdin.readBuffer(addr hdr[0],6)==6:
    let op = int(hdr[0])
    let r = int(hdr[1])
    let w = int(hdr[2])+256*int(hdr[3])
    let h = int(hdr[4])+256*int(hdr[5])
    var data = newString(w*h+(if op==1: h else: 0))
    if stdin.readBuffer(addr data[0],data.len)!=data.len: quit(2)
    let outp = case op
      of 1: decode(data,w,h)
      of 2: mean(data,w,h,r)
      of 3: edges(data,w,h)
      of 4: contrast(data,w,h,r)
      else: distance(data,w,h)
    stdout.write(outp)
main()
