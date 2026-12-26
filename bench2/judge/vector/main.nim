# Segundo controle. GCC pode vetorizar os laços sem dependência entre colunas.
{.passC: "-mavx2 -O3 -fvect-cost-model=unlimited".}
{.passL: "-static".}

proc apply(op,r,w,h:int, a:seq[uint8]):seq[uint8] =
  result = newSeq[uint8](w*h)
  case op
  of 1:
    for y in 0..<h:
      let j = y*w
      let s = j+y+1
      let f = a[s-1]
      if f==0 or (f==2 and y==0):
        copyMem(addr result[j],unsafeAddr a[s],w)
      elif f==2:
        for x in 0..<w: result[j+x] = result[j-w+x]+a[s+x]
      else:
        var left,diag:int
        for x in 0..<w:
          let up = if y==0: 0 else: int(result[j-w+x])
          var p = left
          if f==3: p = (left+up) shr 1
          if f==4:
            let u = abs(up-diag)
            let v = abs(left-diag)
            let t = abs(left+up-2*diag)
            if v<u and v<=t: p=up
            elif t<min(u,v): p=diag
          left = (p+int(a[s+x])) and 255
          diag = up
          result[j+x] = uint8(left)
  of 2:
    var sums = newSeq[int32](w)
    for k in 0..<min(h,r):
      for x in 0..<w: sums[x]+=int32(a[k*w+x])
    for y in 0..<h:
      if y+r<h:
        for x in 0..<w: sums[x]+=int32(a[(y+r)*w+x])
      if y>r:
        for x in 0..<w: sums[x]-=int32(a[(y-r-1)*w+x])
      var total:int32
      for x in 0..<min(w,r): total+=sums[x]
      let rows=min(h,y+r+1)-max(0,y-r)
      for x in 0..<w:
        if x+r<w: total+=sums[x+r]
        if x>r: total-=sums[x-r-1]
        let n=int32(rows*(min(w,x+r+1)-max(0,x-r)))
        result[y*w+x]=uint8((total+(n shr 1)) div n)
  of 3:
    for y in 0..<h:
      let b=y*w
      let t=max(0,y-1)*w
      let d=min(h-1,y+1)*w
      template edge(x,l,u:untyped) =
        block:
          template p(i:int):int16 = int16(a[i])
          let m=p(d+u)-p(t+l)
          let n=p(t+u)-p(d+l)
          let gx=m+n+2*(p(b+u)-p(b+l))
          let gy=m-n+2*(p(d+x)-p(t+x))
          result[b+x]=uint8(min(255'i16,abs(gx)+abs(gy)))
      edge(0,0,min(w-1,1))
      for x in 1..<w-1: edge(x,x-1,x+1)
      edge(w-1,max(0,w-2),w-1)
  of 4:
    # Double the covered radius, clipping each shift to the nearest edge.
    var low = a
    var high = a
    var nextLow,nextHigh = newSeq[uint8](w*h)
    var radius=0
    while radius<r:
      let k=min(radius*2+1,r-radius)
      for y in 0..<h:
        let b=y*w
        template combine(x,l,u:untyped) =
          nextLow[b+x]=min(low[b+x],min(low[b+l],low[b+u]))
          nextHigh[b+x]=max(high[b+x],max(high[b+l],high[b+u]))
        for x in 0..<min(k,w): combine(x,0,min(w-1,x+k))
        for x in k..<w-k: combine(x,x-k,x+k)
        for x in max(k,w-k)..<w: combine(x,x-k,w-1)
      for y in 0..<h:
        let b=y*w
        let t=max(0,y-k)*w
        let d=min(h-1,y+k)*w
        for x in 0..<w:
          low[b+x]=min(nextLow[b+x],min(nextLow[t+x],nextLow[d+x]))
          high[b+x]=max(nextHigh[b+x],max(nextHigh[t+x],nextHigh[d+x]))
      radius+=k
    for x in 0..<w*h: result[x]=high[x]-low[x]
  else:
    for y in 0..<h:
      let b=y*w
      var v=255
      for x in 0..<w:
        v=if a[b+x]==0: 0 else: min(255,v+1)
        result[b+x]=uint8(v)
      for x in countdown(w-2,0):
        v=min(v+1,int(result[b+x]))
        result[b+x]=uint8(v)
    template merge(i,j:int) =
      for x in 0..<w:
        result[i+x]=uint8(min(uint16(result[i+x]),uint16(result[j+x])+1))
    for y in 1..<h: merge(y*w,(y-1)*w)
    for y in countdown(h-2,0): merge(y*w,(y+1)*w)

var header:array[6,uint8]
while stdin.readBuffer(addr header[0],6)==6:
  let op=int(header[0])
  let w=int(header[2])+256*int(header[3])
  let h=int(header[4])+256*int(header[5])
  var a=newSeq[uint8](w*h+(if op==1: h else: 0))
  if stdin.readBuffer(addr a[0],a.len)!=a.len: quit(2)
  let output=apply(op,int(header[1]),w,h,a)
  discard stdout.writeBuffer(unsafeAddr output[0],output.len)
