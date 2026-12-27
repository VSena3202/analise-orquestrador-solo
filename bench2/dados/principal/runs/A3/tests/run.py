#!/usr/bin/env python3
"""Testes determinísticos: compara o binário com tests/reference.py.

uso: python3 tests/run.py [binário] [--quick] [--seed=N]
"""
import random
import struct
import subprocess
import sys
import threading
import time

import reference

args = [a for a in sys.argv[1:] if not a.startswith("--")]
BIN = args[0] if args else "/tmp/camera"
QUICK = "--quick" in sys.argv
rng = random.Random(next((int(a[7:]) for a in sys.argv if a.startswith("--seed=")), 20240607))


def image(w, h, kind):
    n = w * h
    if kind == "noise": return rng.randbytes(n)
    if kind == "zero": return bytes(n)
    if kind == "full": return b"\xff" * n
    if kind == "binary": return bytes(rng.choice((0, 255)) for _ in range(n))
    if kind == "ramp": return bytes((x * 3 + y * 5) & 255 for y in range(h) for x in range(w))
    if kind == "blocks":
        s = rng.randint(1, 70)
        t = rng.randbytes((w // s + 1) * (h // s + 1))
        return bytes(t[(y // s) * (w // s + 1) + x // s] for y in range(h) for x in range(w))
    if kind == "narrow":                       # médias perto de empates
        v = rng.randint(0, 254)
        return bytes(v + rng.getrandbits(1) for _ in range(n))
    # poucas fontes: distâncias longas
    b = bytearray(rng.randbytes(n).replace(b"\0", b"\1"))
    for _ in range(rng.choice((0, 1, 2, max(1, n // 5000), max(1, n // 200)))):
        b[rng.randrange(n)] = 0
    return bytes(b)


KINDS = ["noise", "zero", "full", "binary", "ramp", "blocks", "narrow", "sparse"]


def frame(op, r, w, h, kind, filters=(0, 1, 2, 3, 4)):
    if op not in (2, 4): r = 0
    body = image(w, h, kind)
    if op == 1:
        fs = [filters[y % len(filters)] if rng.random() < .5 and len(filters) == 5 and h % 2
              else rng.choice(filters) for y in range(h)]
        body = b"".join(bytes([fs[y]]) + body[y * w:(y + 1) * w] for y in range(h))
    return op, r, w, h, body


def encode(f): return struct.pack("<BBHH", *f[:4]) + f[4]


def execute(data, chunk=None):
    if chunk is None:
        p = subprocess.run([BIN], input=data, stdout=subprocess.PIPE, timeout=120)
        return p.returncode, p.stdout
    p = subprocess.Popen([BIN], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)

    def feed():
        i = 0
        while i < len(data):
            k = rng.randint(1, chunk)
            i += p.stdin.write(data[i:i + k])
            if i < 20 * chunk: time.sleep(0.0005)
        p.stdin.close()
    t = threading.Thread(target=feed)
    t.start()
    out = p.stdout.read()
    t.join()
    return p.wait(), out


count = 0


def check(frames, chunk=None):
    global count
    code, out = execute(b"".join(map(encode, frames)), chunk)
    if code: sys.exit(f"código {code}: {[f[:4] for f in frames]}")
    pos = 0
    for f in frames:
        want = reference.run(*f)
        got = out[pos:pos + len(want)]
        pos += len(want)
        count += 1
        if got != want:
            bad = [i for i in range(len(want)) if i >= len(got) or got[i] != want[i]]
            i = bad[0]
            sys.exit(f"ERRO op,r,w,h={f[:4]}: {len(bad)} pixels; primeiro x={i % f[2]} "
                     f"y={i // f[2]} obtido={got[i:i+1].hex()} esperado={want[i]:02x}")
    if pos != len(out): sys.exit("bytes sobrando na saída")


def division_proof():
    """Confere, com inteiros exatos, as constantes de divisão da operação 2.

    As funções são monótonas em S, então basta testar os dois lados de cada limiar.
    """
    f32 = lambda v: struct.unpack("<f", struct.pack("<f", v))[0]

    def near(num, den):                       # inteiro mais próximo, metade ao par
        q, rem = divmod(num, den)
        return q + (2 * rem > den or (2 * rem == den and q & 1))

    def sides(n):
        for k in range(256):
            t = (2 * n * k - n + 1) // 2      # menor S que arredonda para k
            for s in (t - 1, t):
                if 0 <= s <= 255 * n: yield s, (2 * s + n) // (2 * n)

    def bias(n):                              # mesma busca de chooseBias
        low, rec = (1 << 23) // n, f32(1 / n)
        for _ in range(2):
            slack = .5 - n // 2 * rec
            for m in range((low + 255) & ~255, 2 * low + 1, 256):
                bs = [int(k / rec + .5) for k in (m, m - 1)]
                if all(b >= 1 << 23 and b + 256 * n < 1 << 24 and abs(b * rec - k) < slack
                       and abs((b + 255 * n) * rec - k - 255) < slack for b, k in zip(bs, (m, m - 1))):
                    return rec, m, bs
            rec = struct.unpack("<f", struct.pack("<I", struct.unpack("<I", struct.pack("<f", rec))[0] + 1))[0]
        raise AssertionError(n)
    for r in range(1, 64):
        n = (2 * r + 1) ** 2
        if r <= 7:
            sh = 0
            while (1 << (17 + sh)) // n < 65535: sh += 1
            m = -(-(1 << (16 + sh)) // n)
            if r == 1: m, sh = 7282, 0
            assert m < 65536 and 255 * n + n // 2 < 65536
            for s, q in sides(n): assert ((s + n // 2) * m >> 16) >> sh == q, (r, s)
        else:
            rec, m, bases = bias(n)
            a, b = rec.as_integer_ratio()
            for s, q in sides(n):
                assert near((bases[0] + s) * a, b) == m + q, (r, s)
                assert near((bases[1] + s) * a, b) == m - 1 + q, (r, s)
    for a_ in range(8, 128):
        for b_ in range(17, 128, 2):
            n = a_ * b_
            if a_ > b_: continue
            f = f32(1 / n)
            if f <= 1 / n:
                f = struct.unpack("<f", struct.pack("<I", struct.unpack("<I", struct.pack("<f", f))[0] + 1))[0]
            a, b = f.as_integer_ratio()
            for s, q in sides(n): assert near(s * a, b) == q, (n, s)
    for r in range(1, 6):                     # janelas pequenas recortadas (smallmean)
        for n in {i * j for i in range(r + 1, 2 * r + 2) for j in range(r + 1, 2 * r + 2)}:
            sh = 0
            while -(-(1 << (17 + sh)) // n) < 65536: sh += 1
            m = -(-(1 << (16 + sh)) // n)
            assert sh >= 1 and 255 * n + n // 2 < 65536
            for s, q in sides(n): assert ((s + n // 2) * m >> 16) >> sh == q, (n, s)
    for s, q in sides(9): assert (s * 3641 * 2 + 32768) >> 16 == q
    # bordas: (S + 0,25) / n em float, depois inteiro mais próximo
    for n in {i * j for i in range(1, 128) for j in range(1, 128)}:
        for s, q in sides(n):
            assert round(f32((s + .25) / n)) == q, (n, s)


division_proof()
print("constantes de divisão: ok")

example = bytes.fromhex("010003000100" "01FF0203" "050004000100" "07000209")
assert execute(example) == (0, bytes.fromhex("FF010401000102"))
assert execute(b"") == (0, b"")

for w in (1, 2, 3, 15, 16, 17, 31, 32, 33, 47, 64, 65):          # degenerados
    for h in (1, 2, 3, 5, 31, 32, 33):
        check([frame(op, rng.choice((0, 1, 2, 3, 4, 7, 8, 20, 63)), w, h, rng.choice(KINDS))
               for op in (1, 2, 3, 4, 5)])
print("degenerados: ok")
for r in range(64):                                              # todos os raios
    for op in (2, 4):
        check([frame(op, r, rng.randint(1, 200), rng.randint(1, 170), rng.choice(KINDS)) for _ in range(2 if QUICK else 4)])
        check([frame(op, r, 2 * r + 32 * rng.randint(2, 4) + rng.randint(0, 40), 2 * r + rng.randint(1, 40),
                     rng.choice(("full", "narrow", "noise")))])
print("raios: ok")
for fs in ((0,), (1,), (2,), (3,), (4,), (2, 4), (3, 4), (2, 3), (0, 4), (2, 2, 2, 4), (0, 1, 2, 3, 4)):
    for _ in range(4 if QUICK else 12):
        check([frame(1, 0, rng.randint(1, 140), rng.randint(1, 500), rng.choice(KINDS), fs)])
print("filtros: ok")
for _ in range(10 if QUICK else 40):
    check([frame(5, 0, rng.randint(1, 150), rng.randint(200, 700), "sparse")])
    check([frame(3, 0, rng.randint(1, 300), rng.randint(1, 100), rng.choice(KINDS))])
print("distância e contorno: ok")
for i in range(20 if QUICK else 60):                             # lotes mistos, pipe fragmentado
    check([frame(rng.randint(1, 5), rng.randint(0, 63), rng.randint(1, 120), rng.randint(1, 120),
                 rng.choice(KINDS)) for _ in range(rng.randint(1, 12))], chunk=rng.choice((1, 7, 100, 5000)) if i % 3 else None)
print("lotes mistos: ok")
if not QUICK:                                                    # dimensões máximas
    for op, r in ((1, 0), (2, 63), (2, 7), (3, 0), (4, 63), (4, 3), (5, 0)):
        check([frame(op, r, 2048, 300, "noise" if op != 5 else "sparse")])
        check([frame(op, r, 65, 2048, "noise" if op != 5 else "sparse")])
    print("dimensões grandes: ok")
print(f"{count} quadros conferidos")
