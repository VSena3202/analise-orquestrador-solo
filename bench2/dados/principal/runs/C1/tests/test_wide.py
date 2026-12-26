#!/usr/bin/env python3
"""Quadros largos/altos e carga máxima: corretude e tempo (lento)."""
import random
import subprocess
import sys
import time

from reference import frame, run

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
rnd = random.Random(9)


def call(data):
    return subprocess.run([BIN], input=data, stdout=subprocess.PIPE, check=True).stdout


def image(op, w, h, k):
    d = bytearray(rnd.randbytes(w * h)) if k == 0 else bytearray(
        255 * ((x // 130 + y // 130) & 1) for y in range(h) for x in range(w))
    if op == 5:
        d = bytearray(v or 1 for v in d)
        for _ in range(3 if k else w * h // 3000):
            d[rnd.randrange(w * h)] = 0
    if op == 1:
        d = b"".join(bytes([rnd.randrange(5)]) + d[y * w:(y + 1) * w] for y in range(h))
    return bytes(d)


for w, h in ((2048, 300), (2047, 290), (1025, 600), (200, 2048)):
    for op, r in ((1, 0), (2, 63), (2, 46), (2, 7), (2, 1), (3, 0), (4, 63), (4, 20), (4, 1), (5, 0)):
        for k in (0, 1):
            d = image(op, w, h, k)
            assert call(frame(op, r, w, h, d)) == run(op, r, w, h, d), (op, r, w, h, k)
print("largos ok")

for op, r in ((1, 0), (2, 63), (3, 0), (4, 63), (5, 0)):
    many = b"".join(frame(op, r, 512, 256, image(op, 512, 256, i & 1)) for i in range(64))
    two = b"".join(frame(op, r, 2048, 2048, image(op, 2048, 2048, i)) for i in range(2))
    for name, data in (("64x512x256", many), ("2x2048x2048", two)):
        t = time.time()
        out = call(data)
        assert len(out) == 8388608
        print(f"op{op} r={r} {name}: {time.time() - t:.2f}s")
