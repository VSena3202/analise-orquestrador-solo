#!/usr/bin/env python3
"""Compara o binário com a referência ingênua.

uso: python3 tests/run_tests.py [--bin /tmp/camera] [--seed N] [--rounds N]
A referência (tests/reference.nim) é compilada em um diretório temporário e,
por sua vez, conferida em quadros pequenos por definições escritas em Python.
"""
import argparse, os, random, struct, subprocess, sys, tempfile, threading

def frame(op, r, w, h, body):
    return struct.pack('<BBHH', op, r, w, h) + bytes(body)

def pixels(rng, n, w, kind=None):
    kind = kind or rng.choice(['noise', 'flat', 'sparse', 'dense', 'smooth', 'extreme',
                               'veryrare', 'max', 'half', 'none'])
    if kind == 'noise': return rng.randbytes(n)
    if kind == 'flat': return bytes([rng.randrange(256)]) * n
    if kind == 'max': return b'\xff' * n
    if kind == 'none': return bytes(b or 1 for b in rng.randbytes(n))
    if kind == 'extreme': return rng.randbytes(n).translate(bytes([0]*128 + [255]*128))
    if kind == 'half': return rng.randbytes(n).translate(bytes([127]*128 + [128]*128))
    if kind == 'dense':
        k = rng.choice([8, 30, 100, 200])
        return rng.randbytes(n).translate(bytes([0]*k + list(range(k, 256))))
    if kind == 'smooth':
        a, b = rng.uniform(.001, .3), rng.uniform(.001, .3)
        return bytes(int(a*(i % w) + b*(i // w) + rng.random()*4) & 255 for i in range(n))
    o = bytearray(b or 1 for b in rng.randbytes(n))
    c = max(1, n // rng.choice([50, 300, 2000])) if kind == 'sparse' else rng.randrange(1, 4)
    for _ in range(c): o[rng.randrange(n)] = 0
    return bytes(o)

def lines(rng, w, h, mode=None):
    mode = mode or rng.choice(['rand', 'cycle', 'one', 'heavy', 'runs'])
    data = pixels(rng, w*h, w)
    o = bytearray()
    f1 = rng.randrange(5)
    f = f1
    for y in range(h):
        if mode == 'rand': f = rng.randrange(5)
        elif mode == 'cycle': f = y % 5
        elif mode == 'heavy': f = rng.choice([2, 3, 4, 3, 4, 3, 4])
        elif mode == 'runs' and rng.random() < .05: f = rng.randrange(5)
        o.append(f)
        o += data[y*w:(y+1)*w]
    return bytes(o)

def make(rng, op, w, h, r=None, kind=None):
    if op == 1: return frame(1, 0, w, h, lines(rng, w, h, kind))
    if r is None: r = rng.choice([0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 16, 31, 32, 62, 63, rng.randrange(64)])
    if op not in (2, 4): r = 0
    return frame(op, r, w, h, pixels(rng, w*h, w, kind))

def slow(batch):
    """Definições do enunciado, pixel a pixel (só quadros pequenos)."""
    out, p = bytearray(), 0
    while p < len(batch):
        op, r, w, h = struct.unpack_from('<BBHH', batch, p); p += 6
        if op == 1:
            O = [[0]*w for _ in range(h)]
            for y in range(h):
                f = batch[p]; p += 1
                for x in range(w):
                    a = O[y][x-1] if x else 0
                    b = O[y-1][x] if y else 0
                    c = O[y-1][x-1] if x and y else 0
                    q = a+b-c
                    pr = [0, a, b, (a+b)//2, min((a, b, c), key=lambda v: abs(q-v))][f]
                    O[y][x] = (batch[p] + pr) & 255; p += 1
            for row in O: out += bytes(row)
            continue
        s = batch[p:p+w*h]; p += w*h
        z = [(i % w, i//w) for i in range(w*h) if s[i] == 0]
        g = lambda x, y: s[min(max(y, 0), h-1)*w + min(max(x, 0), w-1)]
        for y in range(h):
            for x in range(w):
                if op in (2, 4):
                    v = [s[j*w+i] for j in range(max(0, y-r), min(h, y+r+1))
                         for i in range(max(0, x-r), min(w, x+r+1))]
                    out.append((2*sum(v)+len(v))//(2*len(v)) if op == 2 else max(v)-min(v))
                elif op == 3:
                    k = [(-1, 1), (0, 2), (1, 1)]
                    gx = sum(c*(g(x+1, y+d)-g(x-1, y+d)) for d, c in k)
                    gy = sum(c*(g(x+d, y+1)-g(x+d, y-1)) for d, c in k)
                    out.append(min(255, abs(gx)+abs(gy)))
                else:
                    out.append(min([255] + [abs(x-u)+abs(y-v) for u, v in z]))
    return bytes(out)

def run(cmd, data, chunks=None):
    if chunks is None:
        q = subprocess.run(cmd, input=data, stdout=subprocess.PIPE)
        return q.returncode, q.stdout
    # Entrega em pedaços irregulares: exercita leituras parciais do pipe.
    p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
    def feed():
        i = 0
        while i < len(data):
            n = chunks()
            i += os.write(p.stdin.fileno(), data[i:i+n])
        p.stdin.close()
    t = threading.Thread(target=feed); t.start()
    out = p.stdout.read(); t.join()
    return p.wait(), out

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--bin', default='/tmp/camera')
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--rounds', type=int, default=60)
    a = ap.parse_args()
    here = os.path.dirname(os.path.abspath(__file__))
    tmp = tempfile.mkdtemp()
    ref = os.path.join(tmp, 'ref')
    subprocess.run(['nim', 'c', '-d:release', '--hints:off', '--nimcache:' + tmp + '/nc',
                    '--out:' + ref, os.path.join(here, 'reference.nim')], check=True)
    subprocess.run(['nim', 'c', '-r', '-d:release', '--hints:off', '--nimcache:' + tmp + '/nd',
                    '--out:' + tmp + '/div', os.path.join(here, 'test_division.nim')], check=True)
    rng = random.Random(a.seed)
    checks = 0

    def check(name, data, chunks=None, oracle=None):
        nonlocal checks
        want = oracle(data) if oracle else run([ref], data)[1]
        code, got = run([a.bin], data, chunks)
        checks += 1
        if code or got != want:
            i = next((i for i, (x, y) in enumerate(zip(got, want)) if x != y), -1)
            bad = os.path.join(tmp, 'falha.bin')
            open(bad, 'wb').write(data)
            sys.exit(f'FALHA {name}: codigo={code} tamanho={len(got)}/{len(want)} '
                     f'primeira diferenca={i}; entrada em {bad}')

    ex = bytes.fromhex('010003000100 01FF0203 050004000100 07000209')
    code, got = run([a.bin], ex)
    assert code == 0 and got == bytes.fromhex('FF010401000102'), 'exemplo'
    check('vazio', b'')
    for i in range(150):
        d = b''.join(make(rng, rng.randint(1, 5), rng.randint(1, 12), rng.randint(1, 12),
                          rng.choice([0, 1, 2, 3, 5, 8, 63])) for _ in range(4))
        w = slow(d)
        assert run([ref], d)[1] == w, 'referencia'
        check('pequeno', d, oracle=lambda _: w)
    # Todo raio com borda, miolo e valores extremos.
    for r in range(64):
        for op in (2, 4):
            d = b''.join(make(rng, op, w, h, r, k) for w, h, k in (
                (rng.randint(150, 260), rng.randint(130, 220), 'noise'),
                (rng.randint(1, 200), rng.randint(1, 200), 'extreme'),
                (rng.randint(129, 200), rng.randint(129, 200), 'max'),
                (rng.randint(1, 300), rng.randint(1, 140), None)))
            check(f'op{op} r={r}', d)
    # Degenerados.
    for op in range(1, 6):
        d = b''.join(make(rng, op, w, h) for w, h in (
            (1, 1), (1, 2), (2, 1), (2, 2), (3, 3), (1, 2048), (2048, 1), (2048, 2), (2, 2048),
            (31, 33), (32, 32), (33, 31), (63, 65), (64, 64), (65, 63), (2047, 40), (40, 2047)))
        check(f'degenerado op{op}', d)
    for k in ('rand', 'cycle', 'one', 'heavy', 'runs'):
        for h in (31, 32, 33, 255, 256, 257, 600, 1100):
            check(f'filtros {k} {h}', make(rng, 1, rng.randint(1, 400), h, kind=k))
    for k in ('sparse', 'veryrare', 'dense', 'none', 'noise', 'extreme'):
        for h in (253, 254, 255, 256, 318, 319, 700, 1300):
            check(f'distancia {k} {h}', make(rng, 5, rng.randint(1, 900), h, kind=k))
    # Lotes mistos, também por pipe fragmentado.
    for i in range(a.rounds):
        d = b''.join(make(rng, rng.randint(1, 5), rng.randint(1, rng.choice([40, 400, 1200])),
                          rng.randint(1, rng.choice([40, 400]))) for _ in range(rng.randint(1, 10)))
        check('misto', d, (lambda: rng.choice([1, 5, 6, 7, 1000, 4096, 65536])) if i % 2 else None)
    d = b''.join(make(rng, op, 2048, 2048, kind=None) for op in (2, 5))
    check('limite', d)
    print(f'{checks} verificacoes ok')

if __name__ == '__main__': main()
