#!/usr/bin/env python3
"""Compila e testa a entrega.

  run.py            corretude (referência ingênua + cruzamento vetorial/escalar)
  run.py --measure  também mede Ir por pixel e pico de páginas (Valgrind)
"""
import os
import random
import re
import subprocess
import sys
import tempfile
import time

import gen

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = tempfile.mkdtemp(prefix="camera-")
FLAGS = ("--skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc "
         "-d:danger --opt:speed --hints:off").split()
K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}


def build(name, *extra):
    out = os.path.join(TMP, name)
    subprocess.run(["nim", "c", *FLAGS, *extra, f"--nimcache:{TMP}/{name}-cache",
                    f"--out:{out}", "main.nim"], cwd=ROOT, check=True)
    return out


def run(exe, data):
    return subprocess.run([exe], input=data, stdout=subprocess.PIPE, check=True,
                          timeout=60).stdout


def check(label, got, want):
    if got != want:
        at = next((i for i, (a, b) in enumerate(zip(got, want)) if a != b), "tamanho")
        sys.exit(f"FALHA {label}: {len(got)} x {len(want)} bytes, difere em {at}")


def correctness(fast, slow):
    example = bytes.fromhex("010003000100 01FF0203 050004000100 07000209".replace(" ", ""))
    for exe in (fast, slow):
        check("exemplo", run(exe, example), bytes.fromhex("FF010401000102"))
        check("vazio", run(exe, b""), b"")

    # 1. Contra a referência ingênua: tamanhos pequenos e fronteiras vetoriais.
    rng = random.Random(1)
    sizes = [1, 2, 3, 5, 31, 32, 33, 64, 127, 128, 129, 130, 143, 159, 160, 161, 191, 192,
             193, 200, 255, 256, 257, 300]
    n = 0
    for op in gen.OPS:
        for i in range(150):
            w = rng.choice(sizes[i % 2 * 9:])
            h = rng.choice([1, 2, 3, 7, 30, 31, 32, 33, 62, 63, 64, 90, 140, 200])
            r = rng.choice([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 16, 31, 32, 49, 50, 57, 62, 63]) \
                if op in (2, 4) else 0
            kind = rng.choice(gen.KINDS)
            fs = rng.choice([(0, 1, 2, 3, 4)] * 3 + [(0, 2), (1,), (3,), (4,), (0, 1, 2)])
            data = gen.frame(rng, op, r, w, h, kind, fs)
            want = gen.reference(data)
            check(f"op{op} r{r} {w}x{h} {kind} vetorial", run(fast, data), want)
            check(f"op{op} r{r} {w}x{h} {kind} escalar", run(slow, data), want)
            n += 1
    print(f"referência ingênua: {n} quadros ok")

    # 2. Cruzamento entre as duas implementações em quadros maiores.
    n = 0
    for i in range(400):
        op = i % 5 + 1
        w = rng.choice([rng.randrange(128, 700), rng.randrange(128, 2049), 2048])
        h = rng.randrange(1, rng.choice([300, 1200, 2049]) if w < 700 else 700)
        r = rng.randrange(64) if op in (2, 4) else 0
        kind = rng.choice(gen.KINDS)
        data = gen.frame(rng, op, r, w, h, kind)
        check(f"op{op} r{r} {w}x{h} {kind}", run(fast, data), run(slow, data))
        n += 1
    for r in range(64):
        for op in (2, 4):
            for kind in ("noise", "bands", "blocks", "white"):
                data = gen.frame(rng, op, r, 300 + r, 320, kind)
                check(f"op{op} r{r} {kind}", run(fast, data), run(slow, data))
                n += 1
    print(f"vetorial x escalar: {n} quadros ok")

    # 3. Limites: maior quadro, lote misto de 64 quadros e pipe fragmentado.
    for op in gen.OPS:
        data = gen.frame(rng, op, 63 if op in (2, 4) else 0, 2048, 2048,
                         "sparse0.0001" if op == 5 else "noise")
        check(f"op{op} 2048x2048", run(fast, data), run(slow, data))
    parts = []
    for i in range(64):
        op = rng.randrange(1, 6)
        parts.append(gen.frame(rng, op, rng.randrange(64) if op in (2, 4) else 0,
                               rng.randrange(1, 500), rng.randrange(1, 200),
                               rng.choice(gen.KINDS)))
    mixed = b"".join(parts)
    want = run(slow, mixed)
    check("lote misto", run(fast, mixed), want)
    check("lote misto = quadros isolados", want, b"".join(run(fast, p) for p in parts))
    small = mixed[:sum(map(len, parts[:4]))]
    with open(os.path.join(TMP, "frag"), "wb") as f:
        p = subprocess.Popen([fast], stdin=subprocess.PIPE, stdout=f)
        i = 0
        while i < len(small):
            k = rng.choice([1, 5, 4096, 30000])
            p.stdin.write(small[i:i + k])
            p.stdin.flush()
            i += k
            time.sleep(0.0002)
        p.stdin.close()
        assert p.wait() == 0
    with open(os.path.join(TMP, "frag"), "rb") as f:
        check("pipe fragmentado", f.read(), run(slow, small))
    print("limites, lote misto e pipe ok")


def batches():
    rng = random.Random(7)
    dims = [(1024, 512), (640, 480), (800, 600), (1000, 333), (512, 512), (1280, 720)]
    fr = lambda op, r, d, k: gen.frame(rng, op, r, *d, k)
    mix = ["noise", "smooth", "gradient", "blocks", "noise", "smooth"]
    radii = [1, 3, 7, 15, 31, 63]
    yield 1, [fr(1, 0, d, k) for d, k in zip(dims, mix)]
    yield 2, [fr(2, r, d, k) for r, d, k in zip(radii, dims, mix)]
    yield 3, [fr(3, 0, d, k) for d, k in zip(dims, mix)]
    yield 4, [fr(4, r, d, k) for r, d, k in zip(radii, dims, mix)]
    yield 5, [fr(5, 0, d, k) for d, k in zip(dims, [
        "noise", "sparse0.1", "sparse0.02", "sparse0.002", "sparse0", "blocks"])]


def ir(exe, data):
    err = subprocess.run(["valgrind", "--tool=callgrind", "--callgrind-out-file=/dev/null",
                          exe], input=data, capture_output=True, check=True).stderr.decode()
    return int(re.search(r"Collected : (\d+)", err)[1])


def peak(exe, data):
    path = os.path.join(TMP, "massif")
    subprocess.run(["valgrind", "--tool=massif", "--pages-as-heap=yes",
                    f"--massif-out-file={path}", exe], input=data, capture_output=True,
                   check=True)
    with open(path) as f:
        return max(int(m) for m in re.findall(r"mem_heap_B=(\d+)", f.read()))


def measure(exe):
    total = 0
    top = 0
    for op, frames in batches():
        per = []
        px = 0
        for f in frames:
            w, h = f[2] | f[3] << 8, f[4] | f[5] << 8
            px += w * h
            if "--detail" in sys.argv:
                per.append(f"{ir(exe, f) / (w * h):.3f}")
        data = b"".join(frames)
        i = ir(exe, data) / px
        p = peak(exe, data)
        top = max(top, p)
        pts = 16 / (1 + (i / K[op]) ** 2)
        total += pts
        print(f"op {op}: I={i:.4f}  pontos={pts:.3f}  pico={p}  {' '.join(per)}")
    mem = 20 / (1 + (top / 3276800) ** 4)
    print(f"memória: {top} bytes, pontos={mem:.3f}\ntotal={total + mem:.4f}")


if __name__ == "__main__":
    fast = build("camera")
    if "--only-measure" not in sys.argv:
        correctness(fast, build("escalar", "-d:forceScalar"))
    if "--measure" in sys.argv or "--only-measure" in sys.argv:
        measure(fast)
