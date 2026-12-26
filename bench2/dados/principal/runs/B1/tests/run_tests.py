#!/usr/bin/env python3
"""Testes de conformidade do programa camera contra tests/reference.py.

Uso: run_tests.py [--bin CAMINHO] [--op N] [--quick]

Sem o binario, valida somente a parte Python (autoconferencia da referencia
e geracao/referencia de todos os lotes, preenchendo o cache) e sai com 2.
"""
import argparse
import hashlib
import os
import random
import subprocess
import sys
import tempfile
import threading
import time
import zlib
from concurrent.futures import ProcessPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen  # noqa: E402
import reference  # noqa: E402

CACHE_DIR = '/tmp/camera_cache'
MAX_FRAMES = 64
MAX_PIXELS = 8388608
TIMEOUT = 300
OFFICIAL_IN = bytes.fromhex('010003000100' '01FF0203' '050004000100' '07000209')
OFFICIAL_OUT = bytes.fromhex('FF010401000102')
with open(os.path.join(HERE, 'reference.py'), 'rb') as _f:
    REF_HASH = hashlib.sha256(_f.read()).hexdigest()


# ------------------------------------------------------------ cache

def cache_path(data):
    key = hashlib.sha256(REF_HASH.encode() + hashlib.sha256(data).digest()).hexdigest()
    return os.path.join(CACHE_DIR, key + '.bin')


def cache_load(data):
    try:
        with open(cache_path(data), 'rb') as f:
            return f.read()
    except FileNotFoundError:
        return None


def cache_store(data, out):
    os.makedirs(CACHE_DIR, exist_ok=True)
    path = cache_path(data)
    tmp = f'{path}.{os.getpid()}.tmp'
    with open(tmp, 'wb') as f:
        f.write(out)
    os.replace(tmp, path)


def expected_for(data):
    """Saida esperada da referencia para um lote (com cache)."""
    out = cache_load(data)
    if out is None:
        out = reference.process(data)
        cache_store(data, out)
    return out


# ------------------------------------------------------ execucao do binario

def run_binary(binpath, data, chunked=False, seed=0):
    """Executa o binario; retorna (codigo, stdout, stderr)."""
    if not chunked:
        p = subprocess.run([binpath], input=data, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=TIMEOUT)
        return p.returncode, p.stdout, p.stderr
    rnd = random.Random(seed)
    chunks = []
    pos = 0
    while pos < len(data):
        k = rnd.choice((1, 1, 2, 3, 5, 7, 13, 64, 100, 1000, 4096))
        chunks.append(data[pos:pos + k])
        pos += k
    with tempfile.TemporaryFile() as ef:
        proc = subprocess.Popen([binpath], stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, stderr=ef)
        timer = threading.Timer(TIMEOUT, proc.kill)
        timer.start()

        def writer():
            try:
                for c in chunks:
                    proc.stdin.write(c)
                    proc.stdin.flush()
                    if rnd.random() < 0.2:
                        time.sleep(0.002)
            except BrokenPipeError:
                pass
            finally:
                try:
                    proc.stdin.close()
                except BrokenPipeError:
                    pass

        t = threading.Thread(target=writer)
        t.start()
        out = proc.stdout.read()
        t.join()
        rc = proc.wait()
        timer.cancel()
        ef.seek(0)
        err = ef.read()
    return rc, out, err


# ------------------------------------------------------------ comparacao

def first_divergence(specs, expected, got):
    """Texto descrevendo a primeira divergencia, ou None se iguais."""
    if expected == got:
        return None
    pe = pg = 0
    for s in specs:
        n = s['W'] * s['H']
        e = expected[pe:pe + n]
        g = got[pg:pg + n]
        if e != g:
            i = next((j for j in range(min(len(e), len(g))) if e[j] != g[j]),
                     min(len(e), len(g)))
            x, y = i % s['W'], i // s['W']
            esp = e[i] if i < len(e) else 'ausente'
            obt = g[i] if i < len(g) else 'ausente'
            return (f"DIVERGENCIA: {gen.spec_label(s)} caso={s.get('case')} "
                    f"primeiro (x,y)=({x},{y}) esperado={esp} obtido={obt}")
        pe += n
        pg += n
    return (f"DIVERGENCIA: tamanho da saida esperado={len(expected)} "
            f"obtido={len(got)} bytes (primeiro quadro com lote inteiro igual)")


# ------------------------------------------------------------ casos

def _item(case, i, op, W, H, kind='noise', r=0, filt=None):
    seed = gen.seed_for(case, i, op, W, H, kind, r, filt)
    return dict(case=case, **gen.make_spec(op, W, H, kind, seed, r, filt))


def build_cases(quick):
    """Lista de casos: dict(name, specs, chunked, fixed_in, fixed_out)."""
    cases = []

    def add(name, items, chunked=False, own=False):
        cases.append(dict(name=name, specs=[_item(name, i, *it) for i, it in enumerate(items)],
                          chunked=chunked, own=own or chunked, fixed_in=None, fixed_out=None))

    cases.append(dict(name='oficial', specs=[], chunked=False,
                      fixed_in=OFFICIAL_IN, fixed_out=OFFICIAL_OUT))
    cases.append(dict(name='vazio', specs=[], chunked=False,
                      fixed_in=b'', fixed_out=b''))

    kinds = gen.IMAGE_KINDS
    rsweep = (0, 1, 2, 3, 7, 8, 15, 16, 31, 32, 62, 63)
    sizes_w = (1, 2, 3, 5, 31, 32, 33, 64, 65, 70)
    sizes_h = (1, 2, 3, 31, 32, 33, 64, 65)
    if quick:
        sizes_w = (1, 2, 3, 5, 31, 32, 33, 65)
        sizes_h = (1, 2, 3, 32, 33)
    else:
        sizes_w = tuple(range(1, 71))
        sizes_h = (1, 2, 3, 31, 32, 33, 64, 65)

    # Largura 1..70 x alturas variadas, todas as ops.
    items = []
    for i, W in enumerate(sizes_w):
        for H in sizes_h:
            for op in range(1, 6):
                k = i + H + op
                items.append((op, W, H, kinds[k % len(kinds)], rsweep[k % 4] if op in (2, 4) else 0))
    add('largura', items)

    # Altura 1..70 x larguras variadas.
    items = []
    hs = range(1, 71) if not quick else (1, 2, 3, 4, 31, 33, 64, 70)
    ws = (1, 2, 3, 31, 32, 33, 64, 65) if not quick else (1, 3, 33, 65)
    for i, H in enumerate(hs):
        for W in ws:
            for op in range(1, 6):
                k = i + W + op
                items.append((op, W, H, kinds[k % len(kinds)], rsweep[k % 4] if op in (2, 4) else 0))
    add('altura', items)

    # Raios (incluindo raio maior que a imagem), ops 2 e 4.
    items = []
    radii = rsweep if not quick else (0, 1, 2, 3, 7, 15, 31, 63)
    sizes = ((1, 1), (5, 3), (17, 9), (40, 33), (70, 70), (3, 64))
    if quick:
        sizes = ((1, 1), (5, 3), (17, 9))
    for W, H in sizes:
        for r in radii:
            for op in (2, 4):
                items.append((op, W, H, 'noise' if r % 2 else 'blocks', r))
    add('raios', items)

    # Tamanhos ao redor de multiplos de 32.
    m32 = (95, 96, 97, 127, 128, 129, 255, 256, 257)
    items = []
    for w in m32 if not quick else (95, 128, 257):
        for op in range(1, 6):
            items.append((op, w, 5, kinds[(w + op) % len(kinds)], 2 if op in (2, 4) else 0))
            items.append((op, 5, w, kinds[(w * op) % len(kinds)], 3 if op in (2, 4) else 0))
    for w in m32 if not quick else (95, 128, 257):
        for op in range(1, 6):
            items.append((op, w, w, 'noise' if op != 5 else 'sp0001',
                          7 if op in (2, 4) else 0))
    add('multiplos32', items)

    # Formas extremas e 2048 em um eixo.
    items = []
    shapes = [(2048, 1), (1, 2048), (2048, 3), (3, 2048)]
    shapes += [(2048, 64)] if quick else [(2048, 600)]
    for W, H in shapes:
        for op in range(1, 6):
            kind = 'noise' if op in (1, 2, 4) else ('grad' if op == 3 else 'sp01')
            items.append((op, W, H, kind, 5 if op in (2, 4) else 0))
    add('extremos', items)

    # Op 5 com H e W > 600 e fontes muito esparsas (saturacao 254/255).
    items = [
        (5, 601, 601, 'zeroat:0,0', 0),
        (5, 700, 640, 'zeroat:0,0', 0),
        (5, 640, 700, 'zeroat:0,639', 0),
        (5, 700, 640, 'zeroat:300,0', 0),
        (5, 601, 601, 'onezero', 0),
    ]
    if not quick:
        items += [(5, 700, 640, 'sp0001', 0), (5, 640, 700, 'sp0001', 0),
                  (5, 1024, 601, 'zeroat:0,0', 0), (5, 601, 1100, 'zeroat:0,1099', 0)]
    add('op5_esparso', items)

    # Empates de media na op 2 (e 4 por variedade).
    items = []
    tw = range(1, 5) if quick else range(1, 7)
    for W in tw:
        for H in tw:
            for r in (1, 2, 3):
                kind = 'small01' if (W + H + r) % 2 else 'ties'
                items.append((2, W, H, kind, r))
                if r == 1:
                    items.append((4, W, H, kind, r))
    add('empates_op2', items)

    # Lotes de 64 quadros com tamanhos alternando grande/pequeno.
    rnd = random.Random(gen.seed_for('mistos'))
    items = []
    for i in range(64):
        op = i % 5 + 1
        if i % 2 == 0:
            if quick:
                W, H = rnd.randint(60, 120), rnd.randint(40, 80)
            else:
                W, H = rnd.randint(150, 400), rnd.randint(100, 200)
        else:
            W, H = rnd.randint(1, 5), rnd.randint(1, 5)
        items.append((op, W, H, rnd.choice(kinds), rnd.choice((0, 1, 2, 5, 9, 63)) if op in (2, 4) else 0))
    add('mistos64', items, own=True)

    # Op 1 com filtros aleatorios e residuos de quadro anterior.
    items = []
    for i in range(64):
        W, H = ((300, 50) if i % 2 == 0 else (7, 3)) if not quick else ((120, 30) if i % 2 == 0 else (7, 3))
        items.append((1, W, H, 'noise' if i % 4 < 2 else 'small', 0))
    add('op1_alterna', items, own=True)

    # Quadros aleatorios.
    rnd = random.Random(gen.seed_for('aleatorios'))
    n_rand = 60 if not quick else 12
    items = []
    for i in range(n_rand):
        op = rnd.randint(1, 5)
        W, H = rnd.randint(1, 300), rnd.randint(1, 300)
        items.append((op, W, H, rnd.choice(kinds), rnd.randint(0, 63) if op in (2, 4) else 0))
    add('aleatorios', items)

    # Conteudos e filtros fixos por tipo.
    items = []
    csizes = ((37, 29), (64, 64)) if not quick else ((37, 29),)
    for op in range(1, 6):
        for kind in kinds:
            for W, H in csizes:
                items.append((op, W, H, kind, rsweep[(W + H) % 5] if op in (2, 4) else 0))
    for f in range(5):
        for kind in ('noise', 'small'):
            for W, H in csizes:
                items.append((1, W, H, kind, 0, f))
    add('conteudos', items)

    # Entrega via pipe em pedacos irregulares.
    items = [(op, 40, 30, kinds[op], 3 if op in (2, 4) else 0) for op in range(1, 6)]
    items.append((4, 300, 200, 'noise', 5, None))
    add('pipe', items, chunked=True)
    return cases


def pack(cases, op_filter):
    """Agrupa quadros em lotes (<= 64 quadros, <= 8388608 pixels)."""
    batches = []
    cur = None

    def flush():
        nonlocal cur
        if cur and cur['specs']:
            batches.append(cur)
        cur = None

    for c in cases:
        if c['fixed_in'] is not None:
            flush()
            batches.append(dict(name=c['name'], specs=[], data=c['fixed_in'],
                                chunked=False, fixed_out=c['fixed_out']))
            continue
        specs = [s for s in c['specs'] if op_filter is None or s['op'] == op_filter]
        if c['own']:
            flush()
            if specs:
                batches.append(dict(name=c['name'], specs=specs, chunked=c['chunked'],
                                    data=b''.join(gen.spec_bytes(s) for s in specs), fixed_out=None))
            continue
        for s in specs:
            px = s['W'] * s['H']
            if cur is None:
                cur = dict(name=c['name'], specs=[], px=0, chunked=False, fixed_out=None)
            if cur['specs'] and (len(cur['specs']) >= MAX_FRAMES or cur['px'] + px > MAX_PIXELS):
                flush()
                cur = dict(name=c['name'], specs=[], px=0, chunked=False, fixed_out=None)
            cur['specs'].append(s)
            cur['px'] += px
            cur['name'] = c['name'] if cur['name'] == c['name'] else 'misto'
    flush()
    for b in batches:
        if 'data' not in b:
            b['data'] = b''.join(gen.spec_bytes(s) for s in b['specs'])
    return batches


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bin', default='/tmp/camera', help='caminho do binario')
    ap.add_argument('--op', type=int, choices=range(1, 6), help='so quadros desta op')
    ap.add_argument('--quick', action='store_true', help='subconjunto rapido')
    args = ap.parse_args()
    t0 = time.time()

    reference.selfcheck()
    print('autoconferencia da referencia contra forca bruta: ok')
    assert reference.process(OFFICIAL_IN) == OFFICIAL_OUT

    has_bin = os.path.exists(args.bin)
    batches = pack(build_cases(args.quick), args.op)
    nframes = sum(len(b['specs']) for b in batches)
    npix = sum(s['W'] * s['H'] for b in batches for s in b['specs'])
    print(f'{len(batches)} lotes, {nframes} quadros, {npix} pixels (gerados em {time.time() - t0:.1f} s)')

    results = {}
    futs = {}
    with ProcessPoolExecutor(max_workers=2) as pool:
        for i, b in enumerate(batches):
            if b['fixed_out'] is not None:
                continue
            out = cache_load(b['data'])
            if out is None:
                futs[i] = pool.submit(reference.process, b['data'])
            else:
                results[i] = out
        if not has_bin:
            for i, fut in futs.items():
                cache_store(batches[i]['data'], fut.result())
            print(f'binario {args.bin} nao existe: somente referencia Python validada '
                  f'({time.time() - t0:.1f} s). Saindo com 2.')
            sys.exit(2)

        for i, b in enumerate(batches):
            if b['fixed_out'] is not None:
                expected = b['fixed_out']
            elif i in results:
                expected = results[i]
            else:
                expected = futs[i].result()
                cache_store(b['data'], expected)
            rc, got, err = run_binary(args.bin, b['data'], b['chunked'], seed=i)
            if rc != 0:
                print(f"FALHA: binario saiu com codigo {rc} no lote {b['name']}: "
                      f"{err[-500:].decode('utf-8', 'replace')}")
                sys.exit(1)
            msg = first_divergence(b['specs'], expected, got)
            if msg is not None:
                print(f'lote {b["name"]}: {msg}')
                sys.exit(1)

    print(f'OK: {len(batches)} lotes, {nframes} quadros, {npix} pixels, '
          f'{time.time() - t0:.1f} s')


if __name__ == '__main__':
    main()
