#!/usr/bin/env python3
"""Testes de corretude: python3 tests/run_tests.py [binário] [casos] [semente]"""
import os, random, subprocess, sys, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from generate import make
from reference import run

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
CASES = int(sys.argv[2]) if len(sys.argv) > 2 else 400
SEED = int(sys.argv[3]) if len(sys.argv) > 3 else 1


def execute(data):
    p = subprocess.run([BIN], input=data, capture_output=True, timeout=60)
    assert p.returncode == 0, p.returncode
    assert p.stderr == b""
    return p.stdout


def dribble(data, rng):
    """Entrada por pipe em pedaços de tamanho irregular."""
    p = subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def feed():
        i = 0
        while i < len(data):
            n = rng.choice((1, 5, 700, 4096, 33333))
            os.write(p.stdin.fileno(), data[i:i + n])
            i += n
            time.sleep(0.0002)
        p.stdin.close()
    t = threading.Thread(target=feed)
    t.start()
    out = p.stdout.read()
    t.join()
    assert p.wait() == 0
    return out


def check(name, frames, runner=execute):
    data = b"".join(frames)
    want, got = run(data), runner(data)
    if want != got:
        k = next((i for i, (a, b) in enumerate(zip(want, got)) if a != b), -1)
        heads = [f[:6].hex(" ") for f in frames]
        sys.exit(f"FALHA {name}: byte {k}, tamanhos {len(want)}/{len(got)}, quadros {heads}")


def main():
    rng = random.Random(SEED)
    sample = bytes.fromhex("0100030001 0001FF0203 0500040001 0007000209".replace(" ", ""))
    assert execute(sample) == bytes.fromhex("FF010401000102")
    assert execute(b"") == b""

    # Todas as larguras pequenas, inclusive degeneradas.
    for op in range(1, 6):
        for w in list(range(1, 36)) + [63, 64, 65, 127, 128, 129, 130]:
            check("dimensões", [make(rng, op, rng.choice((0, 1, 2, 5, 40, 63)), w, h)
                                for h in (1, 2, 3, 4, 5, 31, 32, 33, 66)])
    # Todos os raios.
    for r in range(64):
        for op in (2, 4):
            check("raios", [make(rng, op, r, rng.randrange(1, 220), rng.randrange(1, 220))
                            for _ in range(3)])
            check("raios extremos", [make(rng, op, r, 2*r + 1 + d, 2*r + 1 + e, "noise")
                                     for d, e in ((0, 0), (1, -1), (-1, 1), (33, 34))
                                     if 2*r + 1 + d > 0 and 2*r + 1 + e > 0])
    # Combinações de filtros.
    for mask in range(1, 32):
        fs = [f for f in range(5) if mask >> f & 1]
        check("filtros", [make(rng, 1, 0, rng.randrange(1, 120), rng.randrange(1, 260),
                               k, fs) for k in ("noise", "low", "smooth")])
    # Distâncias saturadas atravessando vários blocos.
    for w, h in ((3, 900), (900, 3), (330, 620)):
        check("saturação", [make(rng, 5, 0, w, h, k) for k in ("sparse", "white", "black")])
    # Lotes mistos.
    for i in range(CASES):
        frames = []
        for _ in range(rng.randrange(1, 9)):
            frames.append(make(rng, rng.randrange(1, 6), rng.randrange(64),
                               rng.randrange(1, rng.choice((8, 70, 200))),
                               rng.randrange(1, rng.choice((8, 70, 200)))))
        check("lote misto", frames, execute if i % 10 else lambda d: dribble(d, rng))
    # Extremos de dimensão.
    for op in range(1, 6):
        check("limites", [make(rng, op, r, w, h, "noise")
                          for r in ((1, 3, 7, 8, 17, 18, 63) if op in (2, 4) else (0,))
                          for w, h in ((2048, 1), (1, 2048), (2048, 70), (70, 2048), (2047, 131))])
    print("ok")


main()
