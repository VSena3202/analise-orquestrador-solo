#!/usr/bin/env python3
"""Black-box tests for /tmp/camera.

Runs the binary through stdin/stdout pipes and compares its bytes with reference.py.

Usage:
    python3 -B run_tests.py [--bin /tmp/camera] [--ops 1,2,3,4,5] [--quick]
                            [--seed N] [-v]

    --ops    comma list of ops to test (each op can be tested on its own;
             the spec example needs ops 1 and 5 and is skipped otherwise)
    --quick  reduced sweep, target <= 40 s
    -v       print every process invocation

Exit status: 0 all pass, 1 some failure, 2 usage or self-check error.
Default run target: about 5 minutes. Each process gets at most 64 frames and
8388608 pixels. Input is fed in odd small chunks (with flushes) in the
partial-read cases.
"""
import sys

sys.dont_write_bytecode = True

import argparse
import os
import subprocess
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
if HERE not in sys.path:
    sys.path.insert(0, HERE)

import gen  # noqa: E402
import reference  # noqa: E402

MAX_FRAMES = 64
MAX_PIXELS = 8388608
PROCESS_TIMEOUT = 300.0

SPEC_IN_HEX = "01 00 03 00 01 00 01 FF 02 03 05 00 04 00 01 00 07 00 02 09"
SPEC_OUT_HEX = "FF 01 04 01 00 01 02"

FULL_H = (1, 2, 3, 5, 17, 33, 64, 70, 100)
QUICK_H = (1, 3, 17, 64)
FULL_WIDTHS = (15, 16, 17, 31, 32, 33, 47, 48, 49, 63, 64, 65, 95, 96, 97,
               127, 128, 129, 255, 256, 257, 511, 512, 513, 1023, 1024, 1025,
               2047, 2048)
QUICK_WIDTHS = (16, 17, 31, 32, 33, 64, 65, 255, 256, 2048)
RADIUS_SIZES = ((1, 1), (2, 1), (1, 2), (2, 2), (3, 5), (9, 9), (40, 7), (70, 70),
                (1, 70), (70, 1), (2, 64), (64, 2), (5, 1), (1, 33), (33, 2))
MIX_SIZES = ((1, 1), (1, 300), (300, 1), (2, 2), (7, 3), (129, 5), (64, 64),
             (5, 129), (200, 40), (3, 2048), (255, 3), (17, 33))


class Frame:
    __slots__ = ("op", "r", "W", "H", "kind", "body")

    def __init__(self, op, r, W, H, kind, seed=0):
        self.op = op
        self.r = r
        self.W = W
        self.H = H
        self.kind = kind
        rng = gen.make_rng("frame", op, r, W, H, kind, seed)
        self.body = gen.make_body(op, W, H, kind, rng)

    def encoded(self):
        return gen.encode_frame(self.op, self.r, self.W, self.H, self.body)

    def describe(self):
        return "op=%d r=%d W=%d H=%d kind=%s" % (self.op, self.r, self.W, self.H, self.kind)


class Case:
    def __init__(self, name, frames=None, chunked=False, raw=None):
        self.name = name
        self.frames = frames or []
        self.chunked = chunked
        self.raw = raw  # (input bytes, expected output bytes) for fixed vectors


# ---------------------------------------------------------------- test plan

def _kind_at(op, i):
    kinds = gen.kinds_for(op)
    return kinds[i % len(kinds)]


def op_cases(op, quick, seed):
    cases = []
    kinds = gen.kinds_for(op)
    hs = QUICK_H if quick else FULL_H

    # 1. every W in 1..70 crossed with several H; kinds and radii cycle deterministically
    frames = []
    i = 0
    for W in range(1, 71):
        for H in hs:
            frames.append(Frame(op, (i * 37 + 11) % 64, W, H, kinds[i % len(kinds)], seed))
            i += 1
    cases.append(Case("op%d size sweep W=1..70 H=%s" % (op, ",".join(map(str, hs))), frames))

    # 2. widths around multiples of 16/32
    widths = QUICK_WIDTHS if quick else FULL_WIDTHS
    frames = []
    i = 0
    for W in widths:
        for H in ((1, 3) if quick else (1, 2, 3, 17)):
            frames.append(Frame(op, (i * 13 + 5) % 64, W, H, kinds[(i * 3) % len(kinds)], seed))
            i += 1
    cases.append(Case("op%d widths around 16/32 multiples" % op, frames))

    # 3. thin images (W x H as given; both orientations)
    frames = []
    for j, (W, H) in enumerate(((1, 2048), (2048, 1), (2048, 3), (3, 2048))):
        for k in range(3):
            frames.append(Frame(op, 63 if k == 0 else (j * 7 + k) % 64, W, H,
                                _kind_at(op, 5 * j + 3 * k), seed))
    cases.append(Case("op%d thin 1x2048 2048x1 2048x3 3x2048" % op, frames))

    # 4. radius sweep 0..63 with small sizes (radius larger than the image, W or H = 1, 2)
    frames = []
    for r in range(64):
        for k in range(2):
            W, H = RADIUS_SIZES[(r + 4 * k) % len(RADIUS_SIZES)]
            frames.append(Frame(op, r, W, H, _kind_at(op, r + k), seed))
    cases.append(Case("op%d radius sweep r=0..63" % op, frames))

    # 5. all-255 200x200 with r=63
    if op != 1:
        cases.append(Case("op%d all-255 200x200 r=63" % op,
                          [Frame(op, 63, 200, 200, "const255", seed)]))

    # 6. large frames
    if quick:
        cases.append(Case("op%d large 700x500" % op,
                          [Frame(op, 63, 700, 500, kinds[(op * 5) % len(kinds)], seed)]))
    else:
        cases.append(Case("op%d large frames" % op, [
            Frame(op, 63, 700, 500, "blobs" if op != 1 else "mix:rand", seed),
            Frame(op, 31, 2048, 600, "noise" if op != 1 else "runs2:small", seed),
            Frame(op, 2, 600, 2048, "sparse16" if op != 1 else "long34:rand", seed),
        ]))

    # 7. PNG filter patterns (op 1 only)
    if op == 1:
        frames = []
        i = 0
        for pat in gen.PNG_PATTERNS:
            for res in gen.PNG_RESIDUALS:
                W = (3, 64, 300)[i % 3]
                H = 100 if pat in ("long34", "runs2") else 40
                frames.append(Frame(1, 0, W, H, "%s:%s" % (pat, res), seed))
                i += 1
        cases.append(Case("op1 PNG filter patterns x residuals", frames))
    return cases


def mixed_cases(ops, quick, seed):
    cases = []
    batches = 1 if quick else 2
    for b in range(batches):
        rng = gen.make_rng("mixed", b, seed, ",".join(map(str, ops)))
        frames = []
        for i in range(MAX_FRAMES):
            op = ops[rng.randrange(len(ops))]
            # grow for 32 frames, then shrink; plus a few fixed size changes
            if i < 32:
                W, H = 1 + i * 5, 1 + i * 3
            else:
                W, H = 1 + (63 - i) * 5, 1 + (63 - i) * 3
            if i % 4 == 3:
                W, H = MIX_SIZES[(i + b) % len(MIX_SIZES)]
            kind = gen.kinds_for(op)[rng.randrange(len(gen.kinds_for(op)))]
            frames.append(Frame(op, rng.randrange(64), W, H, kind, seed + b))
        cases.append(Case("mixed batch %d: 64 frames, ops %s, sizes grow then shrink"
                          % (b + 1, ",".join(map(str, ops))), frames))
    # mixed sizes alone, with radius and op changing between frames
    frames = []
    rng = gen.make_rng("mixed-sizes", seed)
    for i in range(32):
        op = ops[i % len(ops)]
        W, H = MIX_SIZES[rng.randrange(len(MIX_SIZES))]
        kind = gen.kinds_for(op)[rng.randrange(len(gen.kinds_for(op)))]
        frames.append(Frame(op, rng.randrange(64), W, H, kind, seed + 7))
    cases.append(Case("mixed sizes shuffled, ops %s" % ",".join(map(str, ops)), frames))
    return cases


def chunked_cases(ops, quick, seed):
    cases = []
    rng = gen.make_rng("chunked", seed)
    frames = []
    for i in range(16 if quick else 32):
        op = ops[i % len(ops)]
        W, H = MIX_SIZES[rng.randrange(len(MIX_SIZES))]
        if W * H > 4000:
            W, H = 37, 19
        kind = gen.kinds_for(op)[rng.randrange(len(gen.kinds_for(op)))]
        frames.append(Frame(op, rng.randrange(64), W, H, kind, seed + 3))
    cases.append(Case("partial reads: odd chunks with flush, ops %s" % ",".join(map(str, ops)),
                      frames, chunked=True))
    for op in ops:
        small = [Frame(op, r, W, H, _kind_at(op, r), seed + 5)
                 for r, (W, H) in zip((0, 2, 9, 63), ((5, 4), (1, 9), (33, 2), (2, 2)))]
        cases.append(Case("op%d partial reads" % op, small, chunked=True))
    return cases


def build_cases(ops, quick, seed):
    cases = [Case("empty input", raw=(b"", b""))]
    if {1, 5} <= set(ops):
        cases.append(Case("spec example", raw=(bytes.fromhex(SPEC_IN_HEX),
                                               bytes.fromhex(SPEC_OUT_HEX))))
    for op in ops:
        cases += op_cases(op, quick, seed)
    cases += mixed_cases(ops, quick, seed)
    cases += chunked_cases(ops, quick, seed)
    return cases


# ---------------------------------------------------------------- running

def batches(frames):
    cur = []
    pix = 0
    for f in frames:
        p = f.W * f.H
        if cur and (len(cur) >= MAX_FRAMES or pix + p > MAX_PIXELS):
            yield cur
            cur = []
            pix = 0
        cur.append(f)
        pix += p
    if cur:
        yield cur


def split_chunks(data, rng):
    i = 0
    n = len(data)
    while i < n:
        k = rng.randint(1, 13) if rng.random() < 0.8 else rng.randint(14, 300)
        yield data[i:i + k]
        i += k


def run_process(binpath, data, chunked, rng, verbose):
    """Run the binary once. Returns (returncode or None on timeout, stdout, stderr)."""
    with tempfile.TemporaryFile() as errf:
        proc = subprocess.Popen([binpath], stdin=subprocess.PIPE,
                                stdout=subprocess.PIPE, stderr=errf)
        out = {}

        def reader():
            out["data"] = proc.stdout.read()

        def writer():
            try:
                if chunked:
                    for chunk in split_chunks(data, rng):
                        proc.stdin.write(chunk)
                        proc.stdin.flush()
                else:
                    proc.stdin.write(data)
                    proc.stdin.flush()
            except (BrokenPipeError, OSError):
                pass
            finally:
                try:
                    proc.stdin.close()
                except (BrokenPipeError, OSError):
                    pass

        tr = threading.Thread(target=reader, daemon=True)
        tw = threading.Thread(target=writer, daemon=True)
        tr.start()
        tw.start()
        tw.join(PROCESS_TIMEOUT)
        try:
            rc = proc.wait(timeout=PROCESS_TIMEOUT)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait()
            rc = None
        tr.join(10)
        errf.seek(0)
        err = errf.read()
    if verbose:
        print("    process: %d bytes in, rc=%s, %d bytes out" % (
            len(data), rc, len(out.get("data", b""))))
    return rc, out.get("data", b""), err


def _byte_at(buf, i):
    return "EOF" if i >= len(buf) else "0x%02x" % buf[i]


def describe_mismatch(frames, expected, got):
    """Return a list of lines describing the first difference, or [] when equal."""
    if expected == got:
        return []
    lines = []
    n = min(len(expected), len(got))
    off = next((i for i in range(n) if expected[i] != got[i]), n)
    if len(expected) != len(got):
        lines.append("output length %d bytes, expected %d" % (len(got), len(expected)))
    if not frames:
        lines.append("first mismatch at output byte %d: expected %s got %s" % (
            off, _byte_at(expected, off), _byte_at(got, off)))
        return lines
    base = 0
    for idx, f in enumerate(frames):
        size = f.W * f.H
        if off < base + size:
            loc = off - base
            lines.append("first mismatch: batch frame #%d (%s) pixel x=%d y=%d, "
                         "output byte %d: expected %s got %s" % (
                             idx, f.describe(), loc % f.W, loc // f.W, off,
                             _byte_at(expected, off), _byte_at(got, off)))
            return lines
        base += size
    lines.append("first mismatch at output byte %d beyond the last frame (%d bytes "
                 "expected): got %s expected %s" % (off, len(expected),
                                                    _byte_at(got, off), _byte_at(expected, off)))
    return lines


def run_case(case, binpath, verbose):
    """Returns (ok, n_frames, n_pixels, n_processes, failure_lines)."""
    failures = []
    if case.raw is not None:
        jobs = [([], case.raw[0], case.raw[1])]
    else:
        jobs = []
        for batch in batches(case.frames):
            data = b"".join(f.encoded() for f in batch)
            jobs.append((batch, data, reference.process(data)))
    n_frames = len(case.frames)
    n_pixels = sum(f.W * f.H for f in case.frames)
    rng = gen.make_rng("chunks", case.name)
    for bi, (batch, data, expected) in enumerate(jobs):
        rc, got, err = run_process(binpath, data, case.chunked, rng, verbose)
        if rc is None:
            failures.append("process %d: TIMEOUT after %.0f s" % (bi, PROCESS_TIMEOUT))
            continue
        if rc != 0:
            tail = err.decode("utf-8", "replace").strip().splitlines()[-3:]
            failures.append("process %d: exit status %d %s" % (bi, rc, " | ".join(tail)))
        if got != expected:
            for line in describe_mismatch(batch, expected, got):
                failures.append("process %d: %s" % (bi, line))
    return (not failures), n_frames, n_pixels, len(jobs), failures


def parse_ops(text):
    try:
        ops = sorted({int(x) for x in text.split(",") if x.strip()})
    except ValueError:
        raise SystemExit("--ops must be a comma list of 1..5")
    if not ops or any(o < 1 or o > 5 for o in ops):
        raise SystemExit("--ops must be a comma list of 1..5")
    return ops


def main():
    ap = argparse.ArgumentParser(description="Black-box tests for /tmp/camera")
    ap.add_argument("--bin", default="/tmp/camera")
    ap.add_argument("--ops", default="1,2,3,4,5")
    ap.add_argument("--quick", action="store_true")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()

    ops = parse_ops(args.ops)
    try:
        reference.selfcheck()
    except AssertionError as e:
        print("reference self-check FAILED, fix reference.py first: %s" % (e,), file=sys.stderr)
        return 2
    if not os.access(args.bin, os.X_OK):
        print("binary not found or not executable: %s" % args.bin, file=sys.stderr)
        return 2

    cases = build_cases(ops, args.quick, args.seed)
    print("ops=%s quick=%s cases=%d" % (",".join(map(str, ops)), args.quick, len(cases)))
    t0 = time.time()
    failed = []
    tot_frames = tot_pix = tot_proc = 0
    for case in cases:
        t1 = time.time()
        ok, nf, npx, nproc, fails = run_case(case, args.bin, args.verbose)
        tot_frames += nf
        tot_pix += npx
        tot_proc += nproc
        status = "PASS" if ok else "FAIL"
        print("[%s] %s: %d frames, %d px, %d process(es), %.1f s" % (
            status, case.name, nf, npx, nproc, time.time() - t1))
        for line in fails[:10]:
            print("       " + line)
        if len(fails) > 10:
            print("       ... %d more" % (len(fails) - 10))
        if not ok:
            failed.append(case.name)
    print("---")
    print("%d cases, %d frames, %d pixels, %d processes, %.1f s" % (
        len(cases), tot_frames, tot_pix, tot_proc, time.time() - t0))
    if failed:
        print("FAILED (%d): %s" % (len(failed), "; ".join(failed)))
        return 1
    print("ALL PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
