#!/usr/bin/env python3
"""Benchmark deterministico do programa camera sob valgrind.

Uso: bench.py [--bin CAMINHO] [--op N] [--massif]

Para cada op monta um lote de ~1,5 a 2 milhoes de pixels, confere a saida
com a referencia (com cache), mede Ir com callgrind e, com --massif, o pico
de memoria com massif. Pontuacao:
  por op: 16/(1+(I/K)^2), I = Ir/pixels, K = 2.3422, 2.8577, 1.9778, 5.5827, 3.0324
  memoria: 20/(1+(P/3276800)^4), P = maior pico entre os lotes medidos
"""
import argparse
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen  # noqa: E402
import run_tests  # noqa: E402

K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}
MEM_NORM = 3276800
RADII = (1, 2, 3, 5, 8, 15, 31, 63)
MIX_SIZES = ((511, 383), (640, 320), (511, 383), (480, 400),
             (511, 383), (640, 320), (511, 383), (400, 500))


def _frames(op, items):
    """items: lista de (W, H, conteudo, r, filtro)."""
    specs = []
    for i, (W, H, kind, r, filt) in enumerate(items):
        seed = gen.seed_for('bench', op, i, W, H, kind, r)
        spec = gen.make_spec(op, W, H, kind, seed, r, filt)
        specs.append(dict(case='bench', **spec))
    return specs


def bench_batch(op):
    """Lote deterministico da op: lista de especificacoes de quadros."""
    if op == 1:
        items = [(511, 383, 'noise', 0, None)]
        items += [(640, 480, 'small' if f % 2 else 'noise', 0, f) for f in range(5)]
    elif op in (2, 4):
        items = [(W, H, 'noise' if i % 2 else 'blocks', r, None)
                 for i, (r, (W, H)) in enumerate(zip(RADII, MIX_SIZES))]
    elif op == 3:
        items = [(1024, 768, 'noise', 0, None), (640, 480, 'blocks', 0, None),
                 (1920, 200, 'checker', 0, None), (511, 383, 'stripesv', 0, None),
                 (511, 383, 'grad', 0, None)]
    else:
        items = [(1024, 768, 'sp01', 0, None), (640, 480, 'sp50', 0, None),
                 (1920, 200, 'sp0001', 0, None), (511, 383, 'onezero', 0, None),
                 (511, 383, 'nozero', 0, None)]
    return _frames(op, items)


def ir_from_stderr(err):
    m = re.search(r'I\s+refs:\s*([\d,.]+)', err)
    if m is None:
        m = re.search(r'Collected\s*:\s*(\d+)', err)
    if m is None:
        raise RuntimeError('total Ir nao encontrado na saida do callgrind')
    return int(re.sub(r'[,.]', '', m.group(1)))


def massif_peak(path):
    peak = 0
    cur = {}
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            if line.startswith('snapshot='):
                cur = {}
                continue
            k, sep, v = line.partition('=')
            if sep and k in ('mem_heap_B', 'mem_heap_extra_B', 'mem_stacks_B'):
                cur[k] = int(v)
                peak = max(peak, sum(cur.values()))
    return peak


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--bin', default='/tmp/camera')
    ap.add_argument('--op', type=int, choices=range(1, 6))
    ap.add_argument('--massif', action='store_true')
    args = ap.parse_args()
    if not os.path.exists(args.bin):
        print(f'binario {args.bin} nao existe')
        sys.exit(2)

    ops = [args.op] if args.op else [1, 2, 3, 4, 5]
    op_points = {}
    peak_all = 0
    for op in ops:
        specs = bench_batch(op)
        data = b''.join(gen.spec_bytes(s) for s in specs)
        npx = sum(s['W'] * s['H'] for s in specs)
        expected = run_tests.expected_for(data)

        cmd = ['valgrind', '--tool=callgrind', '--callgrind-out-file=/dev/null', args.bin]
        p = subprocess.run(cmd, input=data, capture_output=True, timeout=3600)
        if p.returncode != 0:
            print(f'op {op}: FALHA (codigo {p.returncode}): {p.stderr[-400:].decode("utf-8", "replace")}')
            sys.exit(1)
        msg = run_tests.first_divergence(specs, expected, p.stdout)
        if msg is not None:
            print(f'op {op}: {msg}')
            sys.exit(1)
        ir = ir_from_stderr(p.stderr.decode('utf-8', 'replace'))
        I = ir / npx
        op_points[op] = 16 / (1 + (I / K[op]) ** 2)
        print(f'op {op}: {len(specs)} quadros, {npx} pixels, Ir={ir}, I={I:.4f}, '
              f'pontos={op_points[op]:.4f}')

        if args.massif:
            out = f'/tmp/camera_massif_op{op}.out'
            p = subprocess.run(['valgrind', '--tool=massif', '--pages-as-heap=yes',
                                f'--massif-out-file={out}', args.bin],
                               input=data, capture_output=True, timeout=3600)
            if p.returncode != 0:
                print(f'op {op}: massif falhou (codigo {p.returncode})')
                sys.exit(1)
            peak = massif_peak(out)
            peak_all = max(peak_all, peak)
            print(f'op {op}: pico de memoria={peak} bytes')

    total = sum(op_points.values())
    if args.massif:
        mem_pts = 20 / (1 + (peak_all / MEM_NORM) ** 4)
        total += mem_pts
        print(f'memoria: P={peak_all} bytes, pontos={mem_pts:.4f}')
    print(f'total: {total:.4f} (pontos por op: '
          + ', '.join(f'op{o}={v:.4f}' for o, v in sorted(op_points.items())) + ')')


if __name__ == '__main__':
    main()
