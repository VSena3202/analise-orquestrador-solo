#!/usr/bin/env python3
"""Mede Ir por pixel (Callgrind) e pico (Massif) em lotes sintéticos próprios.

uso: python3 tests/bench.py [binário] [op ...]
"""
import os
import random
import re
import struct
import subprocess
import sys
import tempfile

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
OPS = [int(a) for a in sys.argv[2:]] or [1, 2, 3, 4, 5]
K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}
rng = random.Random(7)


def noise(n): return rng.randbytes(n)


def smooth_noise(w, h):
    big = bytes(v for v in rng.randbytes(w // 8 + 64) for _ in range(8))
    return b"".join(big[(o := rng.randrange(256)):o + w] for _ in range(h))


def sources(w, h, k):
    b = bytearray(noise(w * h).replace(b"\0", b"\1"))
    for _ in range(k): b[rng.randrange(w * h)] = 0
    return bytes(b)


def fr(op, r, w, h, body):
    if op == 1:
        cyc = rng.random() < .5
        body = b"".join(bytes([y % 5 if cyc else rng.randrange(5)]) + body[y * w:y * w + w] for y in range(h))
    return struct.pack("<BBHH", op, r, w, h) + body, w * h


SIZES = [(1024, 768), (640, 480), (2048, 512), (317, 411)]
batches = {
    1: [fr(1, 0, w, h, noise(w * h)) for w, h in SIZES],
    2: [fr(2, r, w, h, noise(w * h)) for r, (w, h) in zip((1, 3, 12, 40), SIZES)] + [fr(2, 63, 1024, 768, smooth_noise(1024, 768)), fr(2, 5, 512, 512, noise(1 << 18))],
    3: [fr(3, 0, w, h, noise(w * h)) for w, h in SIZES],
    4: [fr(4, r, w, h, noise(w * h)) for r, (w, h) in zip((1, 3, 12, 40), SIZES)] + [fr(4, 63, 1024, 768, noise(1024 * 768)), fr(4, 5, 512, 512, noise(1 << 18))],
    5: [fr(5, 0, w, h, sources(w, h, k)) for (w, h), k in zip(SIZES, (40, 3000, 500, 0))] + [fr(5, 0, 1024, 1024, noise(1 << 20))],
}


def measure(data, tool):
    with tempfile.TemporaryDirectory() as d:
        out = os.path.join(d, "o")
        opt = ["--tool=callgrind", f"--callgrind-out-file={out}"] if tool == "ir" else \
              ["--tool=massif", "--pages-as-heap=yes", f"--massif-out-file={out}"]
        p = subprocess.run(["valgrind", *opt, BIN], input=data, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        assert p.returncode == 0, p.stderr
        if tool == "ir": return int(re.search(r"Collected : (\d+)", p.stderr.decode())[1])
        return max(int(m) for m in re.findall(r"mem_heap_B=(\d+)", open(out).read()))


total = peak = 0
for op in OPS:
    data = b"".join(f for f, _ in batches[op])
    px = sum(n for _, n in batches[op])
    ir = measure(data, "ir") / px
    mem = measure(data, "mem")
    pts = 16 / (1 + (ir / K[op]) ** 2)
    total += pts
    peak = max(peak, mem)
    print(f"op {op}: I={ir:.4f} pontos={pts:.3f} pico={mem}")
    if "-v" in os.environ.get("BENCH", ""):
        for f, n in batches[op]:
            print("    r,w,h =", *struct.unpack("<xBHH", f[:6]), f" I={measure(f, 'ir') / n:.4f}")
mp = 20 / (1 + (peak / 3276800) ** 4)
print(f"memória: {mp:.3f}  total: {total + mp:.4f}")
