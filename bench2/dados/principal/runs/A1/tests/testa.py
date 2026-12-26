#!/usr/bin/env python3
"""Compara o binário com a referência. Uso: testa.py [binário] [rodadas] [semente]

Cada lote é executado com a entrada inteira e, em parte dos casos, por um pipe
que entrega pedaços de tamanho irregular.
"""
import random
import struct
import subprocess
import sys
import threading

import referencia as ref

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
RODADAS = int(sys.argv[2]) if len(sys.argv) > 2 else 150
rnd = random.Random(int(sys.argv[3]) if len(sys.argv) > 3 else 1)


def pixels(n, w):
    k = rnd.randrange(10)
    if k == 0:
        return bytes(n)
    if k == 1:
        return b"\xff" * n
    if k == 2:
        return rnd.randbytes(n)
    if k == 3:                                   # extremos
        return bytes(rnd.choice((0, 255)) for _ in range(n))
    if k == 4:                                   # fontes raras
        b = bytearray(b"\x09" * n)
        for _ in range(rnd.randrange(4)):
            b[rnd.randrange(n)] = 0
        return bytes(b)
    if k == 5:                                   # rampa
        return bytes((i % w + 3 * (i // w)) & 255 for i in range(n))
    if k == 6:                                   # degraus verticais e horizontais
        p, q = rnd.randint(1, 140), rnd.randint(1, 140)
        return bytes(255 * (((i % w) // p + (i // w) // q) & 1) for i in range(n))
    if k == 7:                                   # quase constante
        a = rnd.randrange(255)
        return bytes(a + (rnd.random() < .5) for _ in range(n))
    if k == 8:
        d = rnd.random() ** 3
        return bytes(0 if rnd.random() < d else 200 for _ in range(n))
    return rnd.randbytes(n).replace(b"\0", b"\1")


def quadro(op, r, w, h, px=None):
    r = r if op in (2, 4) else 0
    if op == 1:
        k = rnd.randrange(8)
        b = bytearray()
        for _ in range(h):
            f = k if k < 5 else rnd.choice((3, 4)) if k == 5 else rnd.choice((2, 2, 3, 4)) if k == 6 else rnd.randrange(5)
            b.append(f)
            b += pixels(w, w) if px is None else px[:w]
        body = bytes(b)
    else:
        body = pixels(w * h, w) if px is None else px
    return op, r, w, h, body


def codifica(q):
    return struct.pack("<BBHH", *q[:4]) + q[4]


def executa(data, pedacos=False):
    if not pedacos:
        p = subprocess.run([BIN], input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        assert not p.stderr
        return p.returncode, p.stdout
    p = subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)

    def alimenta():
        i = 0
        while i < len(data):
            n = rnd.choice((1, 2, 5, 97, 1000, 4097, 30000))
            p.stdin.write(data[i:i + n])
            i += n
        p.stdin.close()
    t = threading.Thread(target=alimenta)
    t.start()
    out = p.stdout.read()
    t.join()
    return p.wait(), out


def confere(quadros, nome, pedacos=False):
    esp = b"".join(ref.processa(*q) for q in quadros)
    rc, out = executa(b"".join(map(codifica, quadros)), pedacos)
    if rc == 0 and out == esp:
        return
    print("FALHA", nome, "código", rc, "tamanho", len(out), len(esp))
    p = 0
    for q in quadros:
        n = q[2] * q[3]
        a, b = out[p:p + n], esp[p:p + n]
        if a != b:
            i = next((i for i in range(min(len(a), n)) if a[i] != b[i]), len(a))
            print(" op/r/w/h", q[:4], "x,y", i % q[2], i // q[2],
                  "obtido", a[i:i + 8].hex(), "esperado", b[i:i + 8].hex())
            break
        p += n
    sys.exit(1)


assert executa(b"") == (0, b"")
ex = bytes.fromhex("010003000100" "01FF0203" "050004000100" "07000209")
assert executa(ex) == (0, bytes.fromhex("FF010401000102"))

dims = [1, 2, 3, 4, 5, 7, 8, 15, 16, 17, 31, 32, 33, 34, 63, 64, 65, 66, 96, 97, 127, 128, 129]
raios = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 11, 12, 15, 16, 21, 22, 23, 24, 31, 32, 40, 46, 47, 48, 56, 57, 58, 62, 63]

for op in range(1, 6):                           # degenerados
    for w, h in ((1, 1), (1, 2), (2, 1), (1, 200), (200, 1), (2, 2), (3, 3)):
        for r in ((0, 1, 2, 63) if op in (2, 4) else (0,)):
            confere([quadro(op, r, w, h) for _ in range(4)], "degenerado")
print("degenerados ok", flush=True)

for r in range(64):                              # todos os raios
    for op in (2, 4):
        confere([quadro(op, r, 2 * r + 1 + rnd.randrange(12), 2 * r + 2 + rnd.randrange(12))], "raio")
print("raios ok", flush=True)

for i in range(RODADAS):
    qs = [quadro(rnd.randint(1, 5), rnd.choice(raios), rnd.choice(dims + [rnd.randint(1, 300)]),
                 rnd.choice(dims + [rnd.randint(1, 300)])) for _ in range(rnd.randint(1, 6))]
    confere(qs, "misto %d" % i, i % 3 == 0)
print("mistos ok", flush=True)

for op in range(1, 6):                           # dimensões máximas em um eixo
    for w, h in ((2048, 70), (70, 2048), (2047, 41), (33, 2047)):
        confere([quadro(op, rnd.choice((1, 5, 20, 63)), w, h) for _ in range(2)], "grande")
print("grandes ok", flush=True)

for r in (45, 46, 47, 55, 56, 57, 58, 60, 63):   # degraus que esticam o resto da média
    for p in (2 * r + 1, r, 2 * r):
        w, h = 2 * r + 40, 6 * r + 20
        px = bytes(255 * (((y // p) + (x // p) * (p == r)) & 1) for y in range(h) for x in range(w))
        confere([quadro(2, r, w, h, px)], "degrau r=%d p=%d" % (r, p))
print("degraus ok")
