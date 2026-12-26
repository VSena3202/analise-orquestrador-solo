"""Valores esperados, sem chamar a referência Nim."""
from collections import deque

RULES = {
    2: ('up','down','even','odd'),
    3: ('replicate','reflect101','pad_zero','black_border','wrap','keep_border','center'),
}

def decode(data,w,h):
    prev=[0]*(w+1)
    out=bytearray()
    for y in range(h):
        j=y*(w+1)
        f=data[j]
        row=[0]
        for x,res in enumerate(data[j+1:j+w+1]):
            a,b,c=row[-1],prev[x+1],prev[x]
            p=a+b-c
            pred=(0,a,b,(a+b)//2,min((a,b,c),key=lambda v:abs(v-p)))[f]
            row.append((res+pred)%256)
        out.extend(row[1:])
        prev=row
    return bytes(out)

def smooth(data,w,h,r,tie):
    # Somas correntes de colunas. Somente o quociente final é arredondado.
    cols=[0]*w
    out=bytearray()
    for y in range(-r,h):
        if y+r<h:
            cols=[a+b for a,b in zip(cols,data[(y+r)*w:(y+r+1)*w])]
        if y<0: continue
        if y>r:
            cols=[a-b for a,b in zip(cols,data[(y-r-1)*w:(y-r)*w])]
        height=min(h,y+r+1)-max(0,y-r)
        s=sum(cols[:r])
        for x in range(w):
            if x+r<w:s+=cols[x+r]
            if x>r:s-=cols[x-r-1]
            area=height*(min(w,x+r+1)-max(0,x-r))
            q,rem=divmod(s,area)
            up=tie=='up' or tie=='even' and q%2==1 or tie=='odd' and q%2==0
            out.append(q+(2*rem>area or 2*rem==area and up))
    return bytes(out)

def sobel(data,w,h,mode):
    def index(k,n):
        if mode=='reflect101':return 0 if n==1 else (1 if k<0 else n-2)
        if mode=='wrap':return k%n
        return min(n-1,max(0,k))
    out=bytearray()
    for y in range(h):
        for x in range(w):
            j=y*w+x
            if 0<x<w-1 and 0<y<h-1:
                a,b,c=data[j-w-1:j-w+2]
                d,f=data[j-1],data[j+1]
                g,k,l=data[j+w-1:j+w+2]
            else:
                if mode in ('keep_border','black_border'):
                    out.append(data[j] if mode=='keep_border' else 0)
                    continue
                def pixel(u,v):
                    if not (0<=u<w and 0<=v<h):
                        if mode=='pad_zero':return 0
                        if mode=='center':return data[j]
                        if not 0<=u<w:u=index(u,w)
                        if not 0<=v<h:v=index(v,h)
                    return data[v*w+u]
                a,b,c,d,_,f,g,k,l=[pixel(u,v) for v in range(y-1,y+2) for u in range(x-1,x+2)]
            dx=(c-a)+2*(f-d)+(l-g)
            dy=(g-a)+2*(k-b)+(l-c)
            out.append(min(255,abs(dx)+abs(dy)))
    return bytes(out)

def contrast(data,w,h,r):
    def extrema(row,fn):
        return bytes(fn(row[max(0,i-r):i+r+1]) for i in range(len(row)))
    def plane(fn):
        horizontal=[extrema(data[i:i+w],fn) for i in range(0,w*h,w)]
        vertical=[extrema(bytes(column),fn) for column in zip(*horizontal)]
        return b''.join(map(bytes,zip(*vertical)))
    return bytes(a-b for a,b in zip(plane(max),plane(min)))

def distance(data,w,h):
    q=deque(i for i,v in enumerate(data) if v==0)
    out=bytearray([255])*len(data)
    for i in q:out[i]=0
    while q:
        i=q.popleft()
        if out[i]>=254:continue
        for j in (i-w,i+w,i-1 if i%w else -1,i+1 if i%w<w-1 else -1):
            if 0<=j<len(out) and out[j]==255:
                out[j]=out[i]+1
                q.append(j)
    return bytes(out)

def expected(frame,mode=None):
    if frame[:4]==(2,63,2048,2048) and frame[4].count(255)==2048**2:return frame[4]
    op,r,w,h,data=frame
    if op==1:return decode(data,w,h)
    if op==2:return smooth(data,w,h,r,mode)
    if op==3:return sobel(data,w,h,mode)
    if op==4:return contrast(data,w,h,r)
    if op==5:return distance(data,w,h)
    raise ValueError(op)
