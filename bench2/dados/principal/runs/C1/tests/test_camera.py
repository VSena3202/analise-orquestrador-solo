#!/usr/bin/env python3
"""Compara o binário com a referência. Uso: test_camera.py [binário] [semente] [rodadas]"""
import random
import subprocess
import sys
import threading
import time

from reference import frame, run

BIN = sys.argv[1] if len(sys.argv) > 1 else "/tmp/camera"
SEED = int(sys.argv[2]) if len(sys.argv) > 2 else 1
ROUNDS = int(sys.argv[3]) if len(sys.argv) > 3 else 400
rnd = random.Random(SEED)
EDGE = [1, 2, 3, 4, 7, 8, 15, 16, 17, 31, 32, 33, 47, 48, 63, 64, 65, 95, 96, 97, 127, 128, 129,
        159, 160, 161, 191, 192, 224, 225, 255, 256, 257, 300]


def pixels(n, w, style):
    if style == 0:
        return bytearray(rnd.randbytes(n))
    if style == 1:
        return bytearray(rnd.choice((0, 255)) for _ in range(n))
    if style == 2:                                   # faixas extremas
        k = rnd.randint(1, 140)
        return bytearray(255 * ((i // w // k) & 1) for i in range(n))
    if style == 3:
        k = rnd.randint(1, 140)
        return bytearray(255 * ((i % w // k) & 1) for i in range(n))
    if style == 4:                                   # quase constante
        v = rnd.randint(1, 254)
        b = bytearray([v]) * n
        for _ in range(max(1, n // 500)):
            b[rnd.randrange(n)] = rnd.choice((0, 255, v))
        return b
    if style == 5:                                   # rampa suave com ruído
        return bytearray((i % w + i // w + rnd.randint(0, 3)) & 255 for i in range(n))
    if style == 6:                                   # sem zeros
        return bytearray(rnd.randint(1, 255) for _ in range(n))
    if style == 7:                                   # uma única fonte
        b = bytearray([200]) * n
        b[rnd.randrange(n)] = 0
        return b
    return bytearray([rnd.choice((0, 1, 128, 255))]) * n


def body(op, w, h, style):
    if op != 1:
        return pixels(w * h, w, style)
    kinds = rnd.choice(([0, 1, 2, 3, 4], [3, 4], [4], [3], [2, 4], [2, 3, 4], [2], [1], [1, 2, 3], [0, 4]))
    out = bytearray()
    data = pixels(w * h, w, style)
    for y in range(h):
        out.append(rnd.choice(kinds))
        out += data[y * w:(y + 1) * w]
    return out


def size(limit):
    v = rnd.choice(EDGE) if rnd.random() < .6 else rnd.randint(1, 300)
    return min(v, limit)


def call(data, chunk=None):
    if chunk is None:
        p = subprocess.run([BIN], input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        return p.returncode, p.stdout, p.stderr
    p = subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)

    def feed():
        for i in range(0, len(data), chunk):
            p.stdin.write(data[i:i + chunk])
            p.stdin.flush()
            time.sleep(0.0002)
        p.stdin.close()
    t = threading.Thread(target=feed)
    t.start()
    out = p.stdout.read()
    t.join()
    return p.wait(), out, p.stderr.read()


def check(frames, chunk=None):
    data = b"".join(frame(*f) for f in frames)
    want = [run(*f) for f in frames]
    code, out, err = call(data, chunk)
    if code or err or out != b"".join(want):
        pos = 0
        for f, w in zip(frames, want):
            got = out[pos:pos + len(w)]
            if got != w:
                i = next((i for i, (a, b) in enumerate(zip(got, w)) if a != b), len(got))
                sys.exit(f"FALHA op={f[0]} r={f[1]} w={f[2]} h={f[3]} pixel=({i % f[2]},{i // f[2]}) "
                         f"obtido={got[i:i+4].hex()} esperado={w[i:i+4].hex()} código={code}")
            pos += len(w)
        sys.exit(f"FALHA código={code} stderr={err!r} tamanho={len(out)}/{pos}")


def main():
    sample = bytes.fromhex("01000300010001FF0203" "05000400010007000209")
    assert call(sample) == (0, bytes.fromhex("FF010401000102"), b""), call(sample)
    assert call(b"") == (0, b"", b"")
    for op in range(1, 6):                           # degenerados
        for w, h in ((1, 1), (1, 2), (2, 1), (2, 2), (3, 2), (1, 70), (70, 1), (5, 300), (300, 5), (2, 300)):
            for r in ((0, 1, 5, 7, 8, 46, 47, 63) if op in (2, 4) else (0,)):
                check([(op, r, w, h, body(op, w, h, rnd.randrange(9)))])
    for r in range(64):                              # todos os raios, com extremos
        for style in (1, 2, 3, rnd.choice((0, 4, 5))):
            for op in (2, 4):
                w, h = rnd.randint(2, 200), rnd.randint(2, 330)
                check([(op, r, w, h, body(op, w, h, style))])
    for w, h in ((2048, 3), (3, 2048), (2048, 40), (1000, 330)):
        for op in range(1, 6):
            check([(op, rnd.randint(1, 63) if op in (2, 4) else 0, w, h, body(op, w, h, 5 if op != 5 else 7))])
    for i in range(ROUNDS):                          # lotes mistos
        frames = []
        for _ in range(rnd.randint(1, 5)):
            op, w, h = rnd.randint(1, 5), size(300), size(300)
            r = rnd.choice((0, 1, 2, 3, 4, 5, 6, 7, 8, 15, 31, 46, 47, 63, rnd.randint(0, 63))) if op in (2, 4) else 0
            frames.append((op, r, w, h, body(op, w, h, rnd.randrange(9))))
        check(frames, rnd.choice((None, None, None, 977, 4096)))
    print("ok")


main()
