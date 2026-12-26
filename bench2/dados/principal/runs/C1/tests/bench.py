#!/usr/bin/env python3
"""Mede Ir (Callgrind) e pico (Massif, páginas como heap) em lotes sintéticos por operação."""
import os
import random
import re
import subprocess
import sys
import tempfile

from reference import frame

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}


def image(rnd, w, h, kind):
    if kind == 0:
        return bytearray(rnd.randbytes(w * h))
    if kind == 1:
        return bytearray(((x * 3 + y * 2) // 4 + rnd.getrandbits(3)) & 255 for y in range(h) for x in range(w))
    d = bytearray(b or 1 for b in rnd.randbytes(w * h))
    for _ in range(w * h // (50 if kind == 2 else 20000)):
        d[rnd.randrange(w * h)] = 0
    return d


def batch(op, sizes):
    rnd = random.Random(op)
    out, px = [], 0
    for i, (w, h) in enumerate(sizes):
        r = (1, 63, 3, 31, 7, 15, 2, 47)[i % 8] if op in (2, 4) else 0
        d = image(rnd, w, h, (i % 2) + 2 if op == 5 else i % 2)
        if op == 1:
            d = b"".join(bytes([rnd.randrange(5)]) + d[y * w:(y + 1) * w] for y in range(h))
        out.append(frame(op, r, w, h, d))
        px += w * h
    return b"".join(out), px


def tool(args, data):
    with tempfile.TemporaryDirectory() as t:
        path = os.path.join(t, "o")
        err = subprocess.run(["valgrind", *[a.format(path) for a in args], BIN], input=data,
                             stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, check=True).stderr.decode()
        return err, open(path).read()


def main():
    for name, sizes in (("média", [(640, 480), (512, 512), (333, 401), (800, 300)] * 2),
                        ("grande", [(2048, 700), (1024, 1024)] * 2)):
        total, peak = 0, 0
        for op in range(1, 6):
            data, px = batch(op, sizes)
            ir = int(re.search(r"refs:\s+([\d,]+)", tool(["--tool=callgrind", "--callgrind-out-file={}"], data)[0])[1].replace(",", ""))
            ms = tool(["--tool=massif", "--pages-as-heap=yes", "--massif-out-file={}"], data)[1]
            p = max(map(int, re.findall(r"mem_heap_B=(\d+)", ms)))
            pts = 16 / (1 + (ir / px / K[op]) ** 2)
            peak = max(peak, p)
            total += pts
            print(f"{name:7} op{op} Ir/px={ir / px:.4f} pontos={pts:.3f} pico={p}")
        mem = 20 / (1 + (peak / 3276800) ** 4)
        print(f"{name:7} memória={mem:.3f} total={total + mem:.4f}")


main()
