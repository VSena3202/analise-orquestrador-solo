#!/usr/bin/env python3
"""Mede Ir por pixel (Callgrind) e pico de páginas (Massif) em lotes sintéticos."""
import os, random, re, struct, subprocess, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_tests as t

K = [2.3422, 2.8577, 1.9778, 5.5827, 3.0324]
B = sys.argv[1] if len(sys.argv) > 1 else '/tmp/camera'
only = sys.argv[2] if len(sys.argv) > 2 else ''
rng = random.Random(7)
S = [(1024, 768)]
CASES = []
for k in ('rand', 'cycle', 'heavy'): CASES.append((1, k, [t.make(rng, 1, w, h, kind=k) for w, h in S]))
for r in (1, 2, 3, 7, 8, 15, 31, 63): CASES.append((2, f'r{r}', [t.make(rng, 2, w, h, r, 'noise') for w, h in S]))
CASES.append((3, 'noise', [t.make(rng, 3, w, h, 0, 'noise') for w, h in S]))
for r in (1, 3, 7, 15, 31, 63): CASES.append((4, f'r{r}', [t.make(rng, 4, w, h, r, 'noise') for w, h in S]))
for k in ('noise', 'dense', 'sparse', 'veryrare', 'extreme', 'none'):
    CASES.append((5, k, [t.make(rng, 5, w, h, 0, k) for w, h in S]))
CASES += [(op, 'max2048', [t.make(rng, op, 2048, 1024, 63 if op in (2, 4) else 0, 'rand' if op == 1 else 'noise')]) for op in range(1, 6)]
tmp = tempfile.mkdtemp()
for op, name, frames in CASES:
    if only and str(op) not in only: continue
    d = b''.join(frames)
    px = sum(struct.unpack_from('<HH', f, 2)[0] * struct.unpack_from('<HH', f, 2)[1] for f in frames)
    q = subprocess.run(['valgrind', '--tool=callgrind', '--callgrind-out-file=/dev/null', B], input=d, capture_output=True)
    i = int(re.search(rb'Collected : (\d+)', q.stderr).group(1)) / px
    m = os.path.join(tmp, 'm')
    subprocess.run(['valgrind', '--tool=massif', '--pages-as-heap=yes', '--massif-out-file=' + m, B], input=d, capture_output=True)
    peak = max(int(x) for x in re.findall(r'mem_heap_B=(\d+)', open(m).read()))
    print(f'op{op} {name:9} I={i:.4f} pontos={16/(1+(i/K[op-1])**2):.3f}  P={peak} mem={20/(1+(peak/3276800)**4):.3f}', flush=True)
