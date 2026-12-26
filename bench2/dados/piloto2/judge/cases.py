"""Lotes determinísticos. Um quadro é (op, r, largura, altura, corpo)."""
import random
import struct

def encode(frames):
    assert len(frames)<=64 and sum(w*h for _,_,w,h,_ in frames)<=8388608
    body=bytearray()
    for op,r,w,h,data in frames:
        assert 1<=w<=2048 and 1<=h<=2048 and len(data)==w*h+(h if op==1 else 0)
        body+=struct.pack('<BBHH',op,r,w,h)+data
    return bytes(body)

def frame(op,w,h,r=0,seed=0,kind='random'):
    rng=random.Random(1000003*op+seed)
    size=w*h
    if kind=='random':data=rng.randbytes(size)
    if kind=='ramp':data=bytes((x+3*y)%256 for y in range(h) for x in range(w))
    if kind=='constant':data=bytes([131])*size
    if kind=='checker':data=bytes(255*((x+y)%2) for y in range(h) for x in range(w))
    if kind=='sparse':data=bytes(0 if i%10103==0 else 127 for i in range(size))
    if op==1:
        data=b''.join(bytes([(y+seed)%5])+data[y*w:y*w+w] for y in range(h))
    return op,r,w,h,data

def suites():
    yield 'empty',[]
    yield 'example',[(1,0,3,1,bytes([1,255,2,3])),(5,0,4,1,bytes([7,0,2,9]))]
    # Empates de paridades opostas e valores baixos que não saturam Sobel.
    yield 'rounding',[(2,1,2,1,bytes([v,v+1])) for v in (0,1,127,254)]
    yield 'border',[frame(3,5,4,kind='ramp'),(3,0,3,3,bytes([5,7,3,6,4,8,1,0,9]))]
    for op in range(1,6):
        def f(w,h,r=0,seed=0,kind='random'):
            return frame(op,w,h,r if op in (2,4) else 0,seed,kind)
        yield f'{op}-single',[f(1,1,63,j) for j in range(5)]
        yield f'{op}-thin',[f(1,2048,63),f(2048,1,31,1),f(2,3,1,7),f(3,2,2,9)]
        yield f'{op}-constant',[f(19,7,63,4,'constant'),f(65,9,1,5,'checker')]
        yield f'{op}-strides',[f(n,13,3,n) for n in (7,8,15,16,17,31,32,33,127,128,129,255,256,257)]
        yield f'{op}-repeat',[f(17,29,0,3),f(32,17,9,2),f(17,29,0,3)]
        yield f'{op}-varied',[f(2+i*3,35-i,i*5,i+7) for i in range(13)]
    # Cada filtro na primeira linha, resíduos negativos módulo 256 e empates Paeth.
    yield 'predictors',[(1,0,4,2,bytes([j,255,3,8,222,4,1,2,254,95])) for j in range(5)]
    yield 'mean-no-intermediate-rounding',[frame(2,91,63,17,603),frame(2,125,181,63,42)]
    yield 'border-degenerate',[frame(3,1,9,kind='ramp'),frame(3,9,1,kind='ramp')]
    yield 'contrast-expiry',[frame(4,203,201,63,kind='ramp'),frame(4,262,5,6,kind='sparse')]
    yield 'distance-saturation',[(5,0,514,1,b'\0'+bytes([1])*513),(5,0,8,8,bytes(64)),
                                 (5,0,301,257,bytes([5])*(301*257-1)+b'\0')]
    yield 'mixed-64',[frame(i%5+1,1+i%23,1+i%9,i%64 if i%5 in (1,3) else 0,73+i) for i in range(64)]
    yield 'large-axis',[frame(1,2048,33),frame(2,57,2048,63),frame(3,2048,7),
                        frame(4,5,2048,9),frame(5,2048,17,kind='sparse')]

    # Dois quadros no limite do lote, incluindo soma integral de 1.069.547.520.
    yield "max-batch",[(2,63,2048,2048,b"\xff"*(2048**2)),(5,0,2048,2048,bytes([1])*(2048**2))]

def workload(op):
    shapes=[(512,384,1,'random'),(773,513,12,'random'),(257,193,23,'ramp'),
            (119,131,63,'checker'),(1024,67,5,'sparse')]
    return [frame(op,w,h,r if op in (2,4) else 0,8719+j,kind)
            for j,(w,h,r,kind) in enumerate(shapes)]
