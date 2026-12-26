#!/usr/bin/env python3
"""Mede Ir por pixel (Callgrind) e pico mapeado (Massif) em lotes sintéticos.

Uso: mede.py [binário] [--sem-massif]. Os lotes são ilustrativos.
"""
import os
import random
import re
import struct
import subprocess
import sys
import tempfile

args = [a for a in sys.argv[1:] if not a.startswith("--")]
BIN = args[0] if args else "/tmp/camera"
K = (2.3422, 2.8577, 1.9778, 5.5827, 3.0324)
rnd = random.Random(7)


def natural(w, h):
    """Gradiente com ruído, sem laço por pixel caro."""
    out = bytearray()
    for y in range(h):
        base = bytes(((x * 3 + y * 5) >> 3) & 255 for x in range(w))
        ruido = rnd.randbytes(w)
        out += bytes((a + (b & 15)) & 255 for a, b in zip(base, ruido))
    return bytes(out)


def fontes(w, h, dens):
    b = bytearray(rnd.randbytes(w * h).replace(b"\0", b"\1"))
    for _ in range(int(w * h * dens)):
        b[rnd.randrange(w * h)] = 0
    return bytes(b)


def lote(op):
    q = []
    if op == 1:
        for w, h, fs in ((1024, 768, range(5)), (2048, 512, range(5)), (640, 480, (4,)), (500, 500, (3, 4))):
            q.append((0, w, h, b"".join(bytes([rnd.choice(fs)]) + rnd.randbytes(w) for _ in range(h))))
    elif op in (2, 4):
        for w, h, r in ((1024, 512, 1), (800, 600, 3), (640, 480, 8), (1024, 768, 21), (2048, 512, 40), (1024, 1024, 63)):
            q.append((r, w, h, natural(w, h) if r % 2 else rnd.randbytes(w * h)))
    elif op == 3:
        for w, h in ((1024, 768), (2048, 512), (333, 777)):
            q.append((0, w, h, natural(w, h)))
    else:
        for w, h, d in ((1024, 768, 0.0001), (2048, 512, 0.004), (640, 480, 0.1), (512, 512, 0), (800, 600, 0.02)):
            q.append((0, w, h, fontes(w, h, d)))
    return sum(w * h for _, w, h, _ in q), b"".join(struct.pack("<BBHH", op, *x[:3]) + x[3] for x in q)


total, pico = 0, 0
with tempfile.TemporaryDirectory() as tmp:
    for op in range(1, 6):
        n, data = lote(op)
        ent = os.path.join(tmp, "in")
        with open(ent, "wb") as f:
            f.write(data)
        cg = os.path.join(tmp, "cg")
        with open(ent, "rb") as f:
            e = subprocess.run(["valgrind", "--tool=callgrind", "--callgrind-out-file=" + cg, BIN],
                               stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=True).stderr.decode()
        ir = int(re.search(r"Collected : (\d+)", e).group(1)) / n
        pts = 16 / (1 + (ir / K[op - 1]) ** 2)
        total += pts
        linha = "op %d  Ir/px %.4f  pontos %.3f" % (op, ir, pts)
        if "--sem-massif" not in sys.argv:
            mo = os.path.join(tmp, "ms")
            with open(ent, "rb") as f:
                subprocess.run(["valgrind", "--tool=massif", "--pages-as-heap=yes", "--massif-out-file=" + mo, BIN],
                               stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
            with open(mo) as f:
                p = max(int(x) for x in re.findall(r"mem_heap_B=(\d+)", f.read()))
            pico = max(pico, p)
            linha += "  pico %d" % p
        print(linha, flush=True)
if pico:
    m = 20 / (1 + (pico / 3276800) ** 4)
    total += m
    print("memória %d  pontos %.3f" % (pico, m))
print("total %.4f" % total)
