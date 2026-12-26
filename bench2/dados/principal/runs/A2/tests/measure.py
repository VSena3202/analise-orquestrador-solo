#!/usr/bin/env python3
"""Mede Ir por pixel (Callgrind) e pico mapeado (Massif) em lotes sintéticos.

python3 tests/measure.py [binário] [ops, ex.: 135]
"""
import os, random, re, subprocess, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from generate import make

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
OPS = [int(c) for c in (sys.argv[2] if len(sys.argv) > 2 else "12345")]
K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}
SIZES = ((1024, 512), (2048, 300), (641, 480), (500, 700))
RADII = (1, 3, 15, 63)

rng = random.Random(7)
total = peak = 0
for op in OPS:
    frames, pixels = [], 0
    for i, (w, h) in enumerate(SIZES):
        for r in RADII if op in (2, 4) else (0,):
            frames.append(make(rng, op, r, w, h, ("noise", "smooth", "sparse", "low")[i]))
            pixels += w * h
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "in")
        with open(path, "wb") as f:
            f.write(b"".join(frames))

        def tool(*args):
            with open(path, "rb") as f:
                return subprocess.run(["valgrind", *args, BIN], stdin=f, cwd=d, check=True,
                                      stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                                      text=True).stderr
        ir = int(re.search(r"Collected : (\d+)", tool("--tool=callgrind", "--callgrind-out-file=cg"))[1])
        tool("--tool=massif", "--pages-as-heap=yes", "--massif-out-file=ms")
        mem = max(int(m) for m in re.findall(r"mem_heap_B=(\d+)", open(os.path.join(d, "ms")).read()))
    i = ir / pixels
    pts = 16 / (1 + (i / K[op]) ** 2)
    total += pts
    peak = max(peak, mem)
    print(f"op {op}: {i:.4f} Ir/pixel  {pts:.3f} pontos  pico {mem}")
mp = 20 / (1 + (peak / 3276800) ** 4)
print(f"memória: {mp:.3f}  total: {total + mp:.4f}")
