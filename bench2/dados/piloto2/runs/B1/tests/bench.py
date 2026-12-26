#!/usr/bin/env python3
"""Benchmark do programa de quadros: Ir (callgrind), pico de memória (massif)
e pontuação.

Uso: python3 tests/bench.py [--bin /tmp/camera] [--op N]

Para cada op gera um lote determinístico (1..2 Mpx), roda:
  - nativo: confere a saída com a referência;
  - valgrind --tool=callgrind: Ir total (linha "summary:"); confere a saída;
  - valgrind --tool=massif --pages-as-heap=yes: pico = max de
    mem_heap_B + mem_heap_extra_B + mem_stacks_B; confere a saída.
Dois casos 2048x2048 (op 5 e op 4 com r=63) entram só no cálculo do pico.

Pontos por op: 16*K/(K+I), I = Ir/px, K = 25, 45, 40, 100, 30 (ops 1..5).
Memória: 20*min(1, 4MiB/P), P = maior pico medido. Total máximo: 100.
Se a saída de um lote estiver errada, a op não pontua (0 pontos).
"""

import argparse
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import reference as R  # noqa: E402

K = {1: 25, 2: 45, 3: 40, 4: 100, 5: 30}
MEM_CAP = 4 * 1024 * 1024
SEED = 20261225 + 1000
RADII = (1, 2, 3, 7, 15, 31, 63)
VG_TIMEOUT = 1800
NATIVE_TIMEOUT = 600


def make(op, W, H, rng_seed, kind, r=0, filt="mixed", raw=False):
    rng = random.Random(rng_seed)
    return R.make_frame(op, W, H, rng, kind=kind, r=r, filt=filt, raw=raw,
                        seed=rng_seed)


def batch_frames(op):
    """Lote da op: vários quadros de tamanhos e conteúdos variados."""
    base = SEED + op * 1000
    frames = []
    if op == 1:
        dims = [(640, 480), (1024, 768), (333, 517)]
        kinds = ["natural", "noise", "blocks"]
        for i, ((W, H), kind) in enumerate(zip(dims, kinds)):
            frames.append(make(1, W, H, base + i, kind))
        frames.append(make(1, 333, 517, base + 9, "natural", raw=True))
    elif op in (2, 4):
        dims = [(640, 480), (333, 517)]
        kinds = (["natural", "noise", "blocks", "sparse0"] if op == 2
                 else ["natural", "noise", "extremes", "checker"])
        for i, r in enumerate(RADII):
            W, H = dims[i % 2]
            frames.append(make(op, W, H, base + i, kinds[i % len(kinds)], r=r))
    elif op == 3:
        dims = [(640, 480), (333, 517), (2048, 512)]
        kinds = ["natural", "checker", "noise"]
        for i, ((W, H), kind) in enumerate(zip(dims, kinds)):
            frames.append(make(3, W, H, base + i, kind))
    else:
        dims = [(640, 480), (1024, 768), (333, 517)]
        kinds = ["sparse255", "sparse0", "gradient"]
        for i, ((W, H), kind) in enumerate(zip(dims, kinds)):
            frames.append(make(5, W, H, base + i, kind))
    return frames


def extra_frame(op):
    if op == 5:
        n = 2048 * 2048
        img = bytearray(b"\xff") * n
        for i in random.Random(SEED + 77).sample(range(n), n // 1000):
            img[i] = 0
        return R.Frame(5, 0, 2048, 2048, bytes(img), SEED + 77, "zeros-esparsos")
    return make(4, 2048, 2048, SEED + 78, "natural", r=63)


def run_native(binp, inp, timeout=NATIVE_TIMEOUT):
    with open(inp, "rb") as fh:
        p = subprocess.run([binp], stdin=fh, stdout=subprocess.PIPE,
                           stderr=subprocess.PIPE, timeout=timeout)
    return p.returncode, p.stdout, p.stderr


def run_valgrind(binp, inp, tool_args, timeout=VG_TIMEOUT):
    with open(inp, "rb") as fh:
        p = subprocess.run(["valgrind"] + tool_args + [binp], stdin=fh,
                           stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=timeout)
    return p.returncode, p.stdout, p.stderr


def parse_callgrind(path):
    """Ir total: linha 'summary:' do arquivo do callgrind."""
    total = None
    with open(path, errors="replace") as fh:
        for line in fh:
            if line.startswith("summary:"):
                total = int(line.split()[1])
    return total


def parse_massif(path):
    """Pico: máximo, entre os snapshots, de heap + heap_extra + stacks."""
    peak = 0
    snap = {}
    pat = re.compile(r"^(mem_heap_B|mem_heap_extra_B|mem_stacks_B)=(\d+)")
    with open(path, errors="replace") as fh:
        for line in fh:
            if line.startswith("snapshot="):
                if snap:
                    peak = max(peak, sum(snap.values()))
                snap = {}
                continue
            m = pat.match(line)
            if m:
                snap[m.group(1)] = int(m.group(2))
    if snap:
        peak = max(peak, sum(snap.values()))
    return peak


def write_input(tmpdir, name, frames):
    path = os.path.join(tmpdir, name + ".bin")
    with open(path, "wb") as fh:
        for f in frames:
            fh.write(f.encode())
    return path


def measure(binp, tmpdir, label, frames, want_ir):
    """Mede um lote. Retorna dict com px, Ir, pico e correção."""
    px = sum(f.px for f in frames)
    exp = b"".join(f.expected() for f in frames)
    inp = write_input(tmpdir, label, frames)
    res = {"label": label, "px": px, "ir": None, "peak": None,
           "ok": True, "notes": []}

    rc, out, err = run_native(binp, inp)
    if rc != 0 or out != exp:
        res["ok"] = False
        res["notes"].append("nativo: %s" % ("código %s" % rc if rc != 0 else "saída diferente"))

    if want_ir:
        cg = os.path.join(tmpdir, label + ".callgrind")
        rc, out, err = run_valgrind(binp, inp, ["--tool=callgrind",
                                                "--callgrind-out-file=" + cg])
        if rc != 0 or out != exp:
            res["ok"] = False
            res["notes"].append("callgrind: %s" % ("código %s" % rc if rc != 0 else "saída diferente"))
        res["ir"] = parse_callgrind(cg) if os.path.exists(cg) else None

    ms = os.path.join(tmpdir, label + ".massif")
    rc, out, err = run_valgrind(binp, inp, ["--tool=massif", "--pages-as-heap=yes",
                                            "--massif-out-file=" + ms])
    if rc != 0 or out != exp:
        res["ok"] = False
        res["notes"].append("massif: %s" % ("código %s" % rc if rc != 0 else "saída diferente"))
    res["peak"] = parse_massif(ms) if os.path.exists(ms) else None
    return res


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bin", default="/tmp/camera", help="caminho do binário")
    ap.add_argument("--op", type=int, choices=(1, 2, 3, 4, 5),
                    help="mede apenas a op N (e o caso de memória dela)")
    args = ap.parse_args()

    if not os.path.isfile(args.bin):
        print("binário não encontrado: %s" % args.bin)
        return 1
    if shutil.which("valgrind") is None:
        print("valgrind não encontrado")
        return 1

    ops = [args.op] if args.op else [1, 2, 3, 4, 5]
    tmpdir = tempfile.mkdtemp(prefix="bench_camera_")
    results = []
    try:
        for op in ops:
            frames = batch_frames(op)
            print("gerando lote op %d (%d quadros)..." % (op, len(frames)), flush=True)
            res = measure(args.bin, tmpdir, "op%d" % op, frames, want_ir=True)
            res["op"] = op
            results.append(res)
            print("  medido: %d px, Ir=%s, pico=%s" % (res["px"], res["ir"], res["peak"]), flush=True)

        extras = []
        if args.op in (None, 5):
            extras.append(("extra op5 2048x2048", [extra_frame(5)]))
        if args.op in (None, 4):
            extras.append(("extra op4 2048x2048 r=63", [make(4, 2048, 2048, SEED + 79, "noise", r=63)]))
        for label, frames in extras:
            print("medindo %s (somente pico)..." % label, flush=True)
            res = measure(args.bin, tmpdir, label.replace(" ", "_").replace("=", ""),
                          frames, want_ir=False)
            res["op"] = None
            results.append(res)
            print("  pico=%s" % res["peak"], flush=True)
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)

    # Pontuação
    peaks = [r["peak"] for r in results if r["peak"]]
    P = max(peaks) if peaks else 0
    mem_pts = 20.0 if P == 0 else 20.0 * min(1.0, MEM_CAP / P)

    print()
    print("%-4s %-10s %-14s %-10s %-10s %-6s %-9s %s" % (
        "op", "px", "Ir", "Ir/px", "K", "pts", "saída", "observações"))
    total_op = 0.0
    for r in results:
        if r["op"] is None:
            continue
        I = (r["ir"] / r["px"]) if r["ir"] is not None else None
        pts = 0.0
        if I is not None and r["ok"]:
            pts = 16.0 * K[r["op"]] / (K[r["op"]] + I)
        total_op += pts
        print("%-4d %-10d %-14s %-10s %-10d %-6.2f %-9s %s" % (
            r["op"], r["px"], r["ir"] if r["ir"] is not None else "-",
            ("%.2f" % I) if I is not None else "-", K[r["op"]], pts,
            "ok" if r["ok"] else "ERRADA", "; ".join(r["notes"])))

    print()
    print("%-28s %-14s %-10s %s" % ("caso de memória", "pico (bytes)", "MiB", "observações"))
    for r in results:
        label = "op%d" % r["op"] if r["op"] else r["label"]
        if r["op"] is None:
            label = r["label"]
        if r["peak"] is None:
            print("%-28s %-14s %-10s %s" % (label, "-", "-", "; ".join(r["notes"]) or "sem medida"))
            continue
        print("%-28s %-14d %-10.2f %s" % (label, r["peak"], r["peak"] / (1024 * 1024),
                                         "; ".join(r["notes"])))
    print()
    print("pontos por op (1..5): %.2f de 80" % total_op)
    print("memória: P = %d bytes (%.2f MiB); pontos %.2f de 20" % (P, P / (1024 * 1024), mem_pts))
    total = total_op + mem_pts
    print("TOTAL: %.2f / 100%s" % (total, "" if args.op is None else
                                    "  (parcial: --op %d)" % args.op))
    return 0


if __name__ == "__main__":
    sys.exit(main())
