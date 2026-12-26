#!/usr/bin/env python3
"""Testes reproduzíveis. Uso: python3 tests/run.py [--quick] [--measure]

Compila a entrega com o comando oficial e a versão escalar (-d:portableOnly).
Três níveis: vetores fixos; quadros pequenos contra um oráculo em Python escrito
a partir do enunciado; quadros maiores contra a versão escalar, ela própria
conferida pelo mesmo oráculo. --measure roda Callgrind e Massif.
"""
import os, random, re, struct, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = tempfile.mkdtemp(prefix="camera-")
FLAGS = ("--skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc "
         "-d:useMalloc -d:danger --opt:speed --hints:off").split()


def build(name, *extra):
    out = os.path.join(TMP, name)
    subprocess.run(["nim", "c", *FLAGS, *extra, "--nimcache:" + out + ".cache",
                    "--out:" + out, "main.nim"], cwd=ROOT, check=True)
    return out


def run(exe, data):
    p = subprocess.run([exe], input=data, stdout=subprocess.PIPE, timeout=300)
    assert p.returncode == 0, f"código de saída {p.returncode}"
    return p.stdout


def frame(op, r, w, h, body):
    assert len(body) == (w + (op == 1)) * h
    return struct.pack("<BBHH", op, r, w, h) + body


def oracle(op, r, w, h, b):
    out = bytearray()
    if op == 1:
        up, i = [0] * w, 0
        for _ in range(h):
            f, i = b[i], i + 1
            row = []
            for x in range(w):
                A = row[x - 1] if x else 0
                B, C = up[x], up[x - 1] if x else 0
                p = A + B - C
                pred = [0, A, B, (A + B) // 2,
                        min((abs(p - A), 0, A), (abs(p - B), 1, B),
                            (abs(p - C), 2, C))[2]][f]
                row.append((b[i + x] + pred) & 255)
            i += w
            out += bytes(row)
            up = row
        return bytes(out)
    if op == 5:
        src = [(i % w, i // w) for i in range(w * h) if b[i] == 0]
        return bytes(min([255] + [abs(x - u) + abs(y - v) for u, v in src])
                     for y in range(h) for x in range(w))
    for y in range(h):
        for x in range(w):
            if op == 3:
                P = lambda dx, dy: b[min(max(y + dy, 0), h - 1) * w
                                     + min(max(x + dx, 0), w - 1)]
                gx = sum(k * (P(1, d) - P(-1, d)) for k, d in ((1, -1), (2, 0), (1, 1)))
                gy = sum(k * (P(d, 1) - P(d, -1)) for k, d in ((1, -1), (2, 0), (1, 1)))
                out.append(min(255, abs(gx) + abs(gy)))
                continue
            win = b"".join(b[v * w + max(0, x - r): v * w + min(w, x + r + 1)]
                           for v in range(max(0, y - r), min(h, y + r + 1)))
            if op == 2:
                out.append((2 * sum(win) + len(win)) // (2 * len(win)))
            else:
                out.append(max(win) - min(win))
    return bytes(out)


def body(rng, op, w, h, filters=(0, 1, 2, 3, 4)):
    n = w * h
    kind = rng.randrange(7)
    if kind == 0: px = rng.randbytes(n)
    elif kind == 1: px = bytes([rng.choice((0, 1, 127, 128, 254, 255))]) * n
    elif kind == 2: px = bytes(rng.choices((0, 255), k=n))
    elif kind == 3:
        a, c = rng.randrange(8), rng.randrange(8)
        px = bytes(((x * a + y * c) >> 2) & 255 for y in range(h) for x in range(w))
    elif kind == 4: px = bytes(rng.choices((0, 1, 2, 3, 253, 254, 255), k=n))
    else:                      # fontes raras
        t = bytearray(rng.randbytes(n).replace(b"\0", b"\1"))
        for _ in range(rng.randrange(4)): t[rng.randrange(n)] = 0
        px = bytes(t)
    if op != 1: return px
    return b"".join(bytes([rng.choice(filters)]) + px[y * w:(y + 1) * w]
                    for y in range(h))


def first_diff(a, b):
    return next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))


def batches(cases, exes, want):
    """Agrupa casos em lotes mistos de até 64 quadros e 8 Mi pixels."""
    group, size, count = [], 0, 0
    def flush():
        data = b"".join(frame(*c) for c in group)
        ref = want(group, data)
        for exe in exes:
            got = run(exe, data)
            if got != ref:
                at, pos = first_diff(got, ref), 0
                for c in group:
                    if at < pos + c[2] * c[3]:
                        k = at - pos
                        sys.exit(f"FALHA {exe}: op,r,w,h={c[:4]} x={k % c[2]} y={k // c[2]}")
                    pos += c[2] * c[3]
                sys.exit(f"FALHA {exe}: tamanho {len(got)} != {len(ref)}")
    for c in cases:
        if group and (len(group) == 64 or size + c[2] * c[3] > 8388608):
            flush()
            group, size = [], 0
        group.append(c)
        size += c[2] * c[3]
        count += 1
    flush()
    return count


def case(rng, op, r, w, h, **k):
    return (op, r if op in (2, 4) else 0, w, h, body(rng, op, w, h, **k))


def small_cases(rng, n):
    for i in range(n):
        op = i % 5 + 1
        w, h = (rng.choice((rng.randint(1, 5), rng.randint(1, 70), rng.randint(28, 36)))
                for _ in "wh")
        r = rng.choice((0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 20, 31, 32, 62, 63))
        while op in (2, 4) and w * h * min(w, 2 * r + 1) * min(h, 2 * r + 1) > 600000:
            w = max(1, w // 2)
        if op == 5: w = min(w, 45)
        yield case(rng, op, r, w, h)


def large_cases(rng, n):
    for r in range(64):        # todo raio, nas duas operações de janela
        for op in (2, 4):
            yield case(rng, op, r, rng.randint(100, 330), rng.randint(60, 330))
    for w, h in ((2048, 2048), (2047, 2048), (2048, 1), (1, 2048), (33, 2048), (31, 2048),
                 (2048, 300), (2033, 1100), (47, 1300), (2048, 1201), (1999, 1025)):
        for op in range(1, 6):
            yield case(rng, op, rng.choice((1, 5, 40, 63)), w, h)
    for f in range(5):
        yield case(rng, 1, 0, 700, 130, filters=(f,))
        yield case(rng, 1, 0, 129, 97, filters=(f, rng.randrange(5)))
    for _ in range(n):
        yield case(rng, rng.randint(1, 5), rng.randrange(64),
                   rng.randint(1, 600), rng.randint(1, 400))


def ties(rng):
    """Médias no limiar k+1/2 e a uma unidade dele, em janelas de toda contagem."""
    for r in list(range(1, 64)):
        for w, h in ((min(r + 1, 64), r + 1), (2 * r + 1, r + 2), (r + 2, 2 * r)):
            k = rng.randrange(1, 255)
            t = bytearray(rng.choices((k, k + 1), k=w * h))
            yield (2, r, w, h, bytes(t))
            n = w * h          # janela cobre tudo no centro: soma exata escolhida
            px = [k] * n
            for i in rng.sample(range(n), max(0, min(n, n // 2 + rng.randint(-1, 1)))):
                px[i] += 1
            yield (2, r, w, h, bytes(px))


def arithmetic():
    """Prova a divisão: verifica todo limiar de arredondamento de toda contagem.

    O quociente é monótono em s, então bastam as somas vizinhas dos limiares.
    """
    f32 = lambda x: struct.unpack("f", struct.pack("f", x))[0]
    up = 1 + 1 / 8388608  # espelha tieUp em smooth.nim
    counts = {a * b for a in range(1, 128) for b in range(1, 128)}
    for n in counts:
        inv = f32((up if n % 2 == 0 else 1.0) / n)
        for k in range(255):
            s = ((2 * k + 1) * n + 1) // 2       # menor soma que arredonda a k+1
            assert round(f32(s * inv)) == k + 1 and round(f32((s - 1) * inv)) == k, (n, k)
    for d in range(3, 226):                      # espelha setMagic em smooth.nim
        s = d.bit_length() - 1
        extra = 0
        if 1 << s == d: s, a = s - 1, 1 << 15
        else:
            p = 1 << (16 + s)
            a = (p + d - 1) // d
            if (255 * d + d // 2) * (a * d - p) >= p: a, extra = a - 1, 1
        assert a < 65536 and s >= 1 and 255 * d + d // 2 + extra < 65536
        for v in range(255 * d + 1):
            assert ((v + d // 2 + extra) * a >> 16) * (1 << (16 - s)) >> 16 == (v + d // 2) // d


def slow_pipe(exe, data, ref):
    r, w = os.pipe()
    p = subprocess.Popen([exe], stdin=r, stdout=subprocess.PIPE)
    os.close(r)
    if os.fork() == 0:
        p.stdout.close()
        i, rng = 0, random.Random(5)
        while i < len(data):
            n = rng.choice((1, 3, 7, 1000, 5000))
            i += os.write(w, data[i:i + n])
        os._exit(0)
    os.close(w)
    got = p.stdout.read()
    assert p.wait() == 0 and got == ref
    os.wait()


def synthetic(rng, op):
    """Lote sintético próprio, só para acompanhar custo; não é o do avaliador."""
    for w, h, r in ((1024, 768, 2), (1280, 720, 31), (640, 512, 7), (2048, 1024, 63)):
        yield case(rng, op, r, w, h)


def measure(exe):
    K, total, peak = (25, 45, 40, 100, 30), 0, 0
    for op in range(1, 6):
        cases = list(synthetic(random.Random(op), op))
        px = sum(c[2] * c[3] for c in cases)
        path = os.path.join(TMP, "in")
        with open(path, "wb") as f: f.write(b"".join(frame(*c) for c in cases))
        def vg(*a):
            with open(path, "rb") as f:
                return subprocess.run(["valgrind", *a, exe], stdin=f, check=True,
                                      stdout=subprocess.DEVNULL, stderr=subprocess.PIPE).stderr
        ir = int(re.search(rb"Collected : (\d+)",
                           vg("--tool=callgrind", "--callgrind-out-file=" + TMP + "/cg")).group(1))
        vg("--tool=massif", "--pages-as-heap=yes", "--massif-out-file=" + TMP + "/ms")
        with open(TMP + "/ms") as f:
            mem = max(int(m) for m in re.findall(r"mem_heap_B=(\d+)", f.read()))
        i = ir / px
        total += 16 * K[op - 1] / (K[op - 1] + i)
        peak = max(peak, mem)
        print(f"op {op}: {i:.4f} Ir/pixel, pico {mem / 2**20:.3f} MiB")
    print(f"pontuação estimada: {total + 20 * min(1, 2**22 / peak):.4f}")


def main():
    quick = "--quick" in sys.argv
    exe, ref = build("camera"), build("camera_ref", "-d:portableOnly")
    rng = random.Random(20240611)
    sample = bytes.fromhex("010003000100" "01FF0203" "050004000100" "07000209")
    for e in (exe, ref):
        assert run(e, sample) == bytes.fromhex("FF010401000102")
        assert run(e, b"") == b""
    arithmetic()
    print("exemplo, entrada vazia e aritmética da média: ok")
    truth = lambda group, _: b"".join(oracle(*c) for c in group)
    n = batches(small_cases(rng, 500 if quick else 3000), (exe, ref), truth)
    print(f"{n} quadros pequenos contra o oráculo Python: ok")
    scalar = lambda _, data: run(ref, data)
    n = batches(ties(rng), (exe,), scalar)
    n += batches(large_cases(rng, 60 if quick else 600), (exe,), scalar)
    print(f"{n} quadros contra a versão escalar: ok")
    mixed = b"".join(frame(*case(rng, op, 9, 300, 200)) for op in (5, 1, 4, 3, 2, 1, 5))
    slow_pipe(exe, mixed, run(ref, mixed))
    print("pipe fragmentado: ok")
    if "--measure" in sys.argv: measure(exe)


main()
