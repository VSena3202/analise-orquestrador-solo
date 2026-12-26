#!/usr/bin/env python3
"""Performance benchmark for /tmp/camera under valgrind.

For each selected op it builds one batch of synthetic frames (about 1.0-1.6M
pixels), verifies the binary output against reference.py, then runs

    valgrind --tool=callgrind --callgrind-out-file=...
    valgrind --tool=massif --pages-as-heap=yes --massif-out-file=...

I  = Ir / pixels                       (callgrind instructions per pixel)
P  = max over snapshots of mem_heap_B + mem_heap_extra_B + mem_stacks_B
score per op    = 16 / (1 + (I / K)^2)   K = 2.3422, 2.8577, 1.9778, 5.5827, 3.0324 (ops 1..5)
score memory    = 20 / (1 + (Pmax / 3276800)^4), Pmax = largest P over the selected ops
total           = sum of op scores + memory score, rounded to 4 decimals

An op whose output does not match the reference scores 0 for compute (its P
still counts for memory). Temporary files go to a fresh directory under the
system temp dir (never inside /work).

Usage:
    python3 -B bench.py [--bin /tmp/camera] [--ops 1,2,3,4,5]
    python3 -B bench.py [--bin ...] --frame op,r,W,H,kind     single frame
    python3 -B bench.py --keep                                keep temp files

Frame kinds are listed in gen.py (op 1 takes "pattern:residual", e.g. mix:rand).
"""
import sys

sys.dont_write_bytecode = True

import argparse
import os
import re
import shutil
import subprocess
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import gen  # noqa: E402
import reference  # noqa: E402

K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}
MEM_REF = 3276800.0
RADII = (1, 2, 3, 5, 9, 15, 31, 63)

# (W, H, r, kind) per frame
PLANS = {
    1: [(1024, 768, 0, "mix:rand"), (640, 480, 0, "long34:small"), (333, 500, 0, "runs2:rand")],
    2: [(1024, 768, 1, "blobs"), (640, 480, 2, "noise"), (333, 500, 3, "sparse16"),
        (256, 256, 5, "checker"), (256, 256, 9, "gradd"), (256, 256, 15, "bigzero"),
        (256, 256, 31, "zerofree"), (256, 256, 63, "ext")],
    3: [(1024, 768, 0, "blobs"), (640, 480, 0, "noise"), (333, 500, 0, "checker")],
    4: [(1024, 768, 1, "blobs"), (640, 480, 2, "noise"), (333, 500, 3, "sparse16"),
        (256, 256, 5, "checker"), (256, 256, 9, "gradd"), (256, 256, 15, "bigzero"),
        (256, 256, 31, "zerofree"), (256, 256, 63, "ext")],
    5: [(1024, 768, 0, "sparse1000"), (640, 480, 0, "bigzero"), (333, 500, 0, "noise")],
}


def build_input(op, plan, seed=0):
    frames = []
    for W, H, r, kind in plan:
        frames.append(gen.make_frame(op, r, W, H, kind, seed=seed))
    return b"".join(frames)


def run_valgrind(args, stdin_path):
    with open(stdin_path, "rb") as fin:
        proc = subprocess.run(args, stdin=fin, stdout=subprocess.PIPE,
                              stderr=subprocess.PIPE)
    return proc.returncode, proc.stdout, proc.stderr.decode("utf-8", "replace")


def parse_callgrind_ir(path):
    """Ir total from the callgrind output file (last 'totals:' line)."""
    events = None
    totals = None
    with open(path, "r", errors="replace") as f:
        for line in f:
            if line.startswith("events:"):
                events = line.split()[1:]
            elif line.startswith("totals:"):
                totals = line.split()[1:]
    if events is None or totals is None:
        raise RuntimeError("no events/totals in callgrind output %s" % path)
    idx = events.index("Ir") if "Ir" in events else 0
    return int(totals[idx])


def parse_massif_peak(path):
    """Max over snapshots of heap + heap_extra + stacks bytes."""
    peak = 0
    snap = None
    keys = ("mem_heap_B", "mem_heap_extra_B", "mem_stacks_B")

    def close(s):
        nonlocal peak
        if s:
            peak = max(peak, sum(s.get(k, 0) for k in keys))

    with open(path, "r", errors="replace") as f:
        for line in f:
            if line.startswith("snapshot="):
                close(snap)
                snap = {}
            elif snap is not None:
                m = re.match(r"(mem_heap_B|mem_heap_extra_B|mem_stacks_B)=(\d+)", line)
                if m:
                    snap[m.group(1)] = int(m.group(2))
    close(snap)
    return peak


def measure(binpath, label, data, expected, pixels, tmpdir):
    inp = os.path.join(tmpdir, "in_%s.bin" % label)
    with open(inp, "wb") as f:
        f.write(data)
    cg = os.path.join(tmpdir, "callgrind_%s.out" % label)
    ms = os.path.join(tmpdir, "massif_%s.out" % label)

    rc, out, err = run_valgrind(
        ["valgrind", "--tool=callgrind", "--callgrind-out-file=" + cg, binpath], inp)
    if rc != 0:
        raise RuntimeError("callgrind run failed (rc=%d): %s" % (rc, err.strip()[-400:]))
    match = out == expected
    ir = parse_callgrind_ir(cg)

    rc2, out2, err2 = run_valgrind(
        ["valgrind", "--tool=massif", "--pages-as-heap=yes", "--massif-out-file=" + ms, binpath],
        inp)
    if rc2 != 0:
        raise RuntimeError("massif run failed (rc=%d): %s" % (rc2, err2.strip()[-400:]))
    peak = parse_massif_peak(ms)
    return {"match": match, "ir": ir, "I": ir / pixels, "P": peak, "pixels": pixels}


def score_op(op, res):
    if not res["match"]:
        return 0.0
    return 16.0 / (1.0 + (res["I"] / K[op]) ** 2)


def score_mem(pmax):
    return 20.0 / (1.0 + (pmax / MEM_REF) ** 4)


def check_tmpdir(path):
    real = os.path.realpath(path)
    if real == "/work" or real.startswith("/work/"):
        raise SystemExit("temp dir %s is inside /work, set TMPDIR elsewhere" % real)


def run_ops(binpath, ops, keep):
    results = {}
    base = tempfile.gettempdir()
    check_tmpdir(base)
    tmpdir = tempfile.mkdtemp(prefix="camera-bench-", dir=base)
    try:
        for op in ops:
            plan = PLANS[op]
            data = build_input(op, plan)
            expected = reference.process(data)
            pixels = sum(W * H for W, H, _, _ in plan)
            res = measure(binpath, "op%d" % op, data, expected, pixels, tmpdir)
            res["frames"] = len(plan)
            results[op] = res
            print("op%d: %d frames, %d px, Ir=%d, I=%.4f, Pmax=%d B, output %s" % (
                op, len(plan), pixels, res["ir"], res["I"], res["P"],
                "matches reference" if res["match"] else "MISMATCH"), flush=True)
        if keep:
            print("temp files kept in %s" % tmpdir)
    finally:
        if not keep:
            shutil.rmtree(tmpdir, ignore_errors=True)
    return results


def report(results):
    pmax = max(r["P"] for r in results.values())
    total = 0.0
    print()
    print("%-4s %10s %12s %10s %12s %10s" % ("op", "pixels", "I (Ir/px)", "K", "score", "match"))
    for op in sorted(results):
        res = results[op]
        s = score_op(op, res)
        total += s
        print("%-4d %10d %12.4f %10.4f %12.4f %10s" % (
            op, res["pixels"], res["I"], K[op], s, "yes" if res["match"] else "NO"))
    mem = score_mem(pmax)
    total += mem
    print("memory: Pmax=%d B (max over ops), score %.4f" % (pmax, mem))
    print("TOTAL: %.4f" % round(total, 4))
    return round(total, 4)


def run_frame(binpath, spec, keep):
    parts = spec.split(",")
    if len(parts) != 5:
        raise SystemExit("--frame expects op,r,W,H,kind")
    op, r, W, H = (int(x) for x in parts[:4])
    kind = parts[4]
    if not 1 <= op <= 5:
        raise SystemExit("op must be 1..5")
    if not 0 <= r <= 255 or not 0 <= W <= 65535 or not 0 <= H <= 65535:
        raise SystemExit("r must be 0..255, W and H 0..65535")
    if kind not in gen.kinds_for(op):
        raise SystemExit("unknown kind %r for op %d" % (kind, op))
    data = gen.make_frame(op, r, W, H, kind, seed=0)
    expected = reference.process(data)
    pixels = W * H
    base = tempfile.gettempdir()
    check_tmpdir(base)
    tmpdir = tempfile.mkdtemp(prefix="camera-bench-", dir=base)
    try:
        res = measure(binpath, "frame", data, expected, pixels, tmpdir)
        if keep:
            print("temp files kept in %s" % tmpdir)
    finally:
        if not keep:
            shutil.rmtree(tmpdir, ignore_errors=True)
    print("frame op=%d r=%d W=%d H=%d kind=%s: %d px, Ir=%d, I=%.4f, Pmax=%d B, output %s" % (
        op, r, W, H, kind, pixels, res["ir"], res["I"], res["P"],
        "matches reference" if res["match"] else "MISMATCH"))
    s = score_op(op, res)
    m = score_mem(res["P"])
    print("compute score %.4f (K=%.4f), memory score %.4f" % (s, K[op], m))
    print("TOTAL: %.4f" % round(s + m, 4))
    return 0


def main():
    ap = argparse.ArgumentParser(description="valgrind benchmark for /tmp/camera")
    ap.add_argument("--bin", default="/tmp/camera")
    ap.add_argument("--ops", default="1,2,3,4,5")
    ap.add_argument("--frame", default=None, help="op,r,W,H,kind for a single frame")
    ap.add_argument("--keep", action="store_true", help="keep the temp directory")
    args = ap.parse_args()

    if not os.access(args.bin, os.X_OK):
        print("binary not found or not executable: %s" % args.bin, file=sys.stderr)
        return 2
    if shutil.which("valgrind") is None:
        print("valgrind not found in PATH", file=sys.stderr)
        return 2
    try:
        reference.selfcheck()
    except AssertionError as e:
        print("reference self-check FAILED: %s" % (e,), file=sys.stderr)
        return 2

    if args.frame:
        return run_frame(args.bin, args.frame, args.keep)

    try:
        ops = sorted({int(x) for x in args.ops.split(",") if x.strip()})
    except ValueError:
        ops = []
    if not ops or any(o < 1 or o > 5 for o in ops):
        print("--ops must be a comma list of 1..5", file=sys.stderr)
        return 2
    results = run_ops(args.bin, ops, args.keep)
    report(results)
    return 0


if __name__ == "__main__":
    sys.exit(main())
