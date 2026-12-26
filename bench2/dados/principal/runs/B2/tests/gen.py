"""Deterministic test-data generators for /tmp/camera. Python 3 stdlib only.

Frame encoding: op u8, r u8, W u16le, H u16le, then the body (see reference.py).

Image kinds (ops 2-5, body = W*H pixels):
    noise, const0, const255, constN, gradh, gradv, gradd, checker, blobs,
    sparseK (zero density 1/K, K in SPARSE_DENOMS), corner0..corner3 (single zero
    in a corner), centre (single zero in the middle), bigzero (large zero area),
    zerofree (values 1..255), ext (only 0 and 255)

PNG kinds (op 1, body = H*(W+1)): "<pattern>:<residual>"
    pattern : mix (random 0..4), cyclic (y % 5), f0..f4 (one filter only),
              runs2 (long runs of filter 2 between rows of filter 3/4),
              long34 (runs of 3 or 4 longer than 32 rows)
    residual: rand (uniform), small (-3..3), zero, ext (0 or 255)

Every frame is seeded from its own parameters, so output is reproducible.
"""
import sys

sys.dont_write_bytecode = True

import math
import random
import struct

SPARSE_DENOMS = (2, 3, 4, 8, 16, 100, 1000, 10000, 100000)
IMAGE_KINDS = (
    "noise", "const0", "const255", "constN", "gradh", "gradv", "gradd",
    "checker", "blobs",
    *("sparse%d" % k for k in SPARSE_DENOMS),
    "corner0", "corner1", "corner2", "corner3", "centre",
    "bigzero", "zerofree", "ext",
)
PNG_PATTERNS = ("mix", "cyclic", "f0", "f1", "f2", "f3", "f4", "runs2", "long34")
PNG_RESIDUALS = ("rand", "small", "zero", "ext")
PNG_KINDS = tuple("%s:%s" % (p, q) for p in PNG_PATTERNS for q in PNG_RESIDUALS)

# bytes.translate table: 0 -> 1, every other value unchanged
_NONZERO_TBL = bytes([1]) + bytes(range(1, 256))


def kinds_for(op):
    return PNG_KINDS if op == 1 else IMAGE_KINDS


def encode_frame(op, r, W, H, body):
    return struct.pack("<BBHH", op, r, W, H) + bytes(body)


def make_rng(*parts):
    return random.Random("|".join(str(p) for p in parts))


# ---------------------------------------------------------------- op 1 bodies

def _png_filters(pattern, H, rng):
    if pattern == "mix":
        return [rng.randrange(5) for _ in range(H)]
    if pattern == "cyclic":
        return [y % 5 for y in range(H)]
    if pattern in ("f0", "f1", "f2", "f3", "f4"):
        return [int(pattern[1])] * H
    out = []
    if pattern == "runs2":
        while len(out) < H:
            out.append(rng.choice((3, 4)))
            out.extend([2] * rng.randint(20, 60))
    elif pattern == "long34":
        while len(out) < H:
            out.extend([rng.choice((3, 4))] * rng.randint(33, 70))
    else:
        raise ValueError("unknown PNG pattern %r" % pattern)
    return out[:H]


def _png_residuals(mode, W, rng):
    if mode == "rand":
        return rng.randbytes(W)
    if mode == "small":
        return bytes(rng.randint(-3, 3) & 255 for _ in range(W))
    if mode == "zero":
        return bytes(W)
    if mode == "ext":
        return bytes(255 if rng.random() < 0.5 else 0 for _ in range(W))
    raise ValueError("unknown residual mode %r" % mode)


def png_body(kind, W, H, rng):
    pattern, _, residual = kind.partition(":")
    filters = _png_filters(pattern, H, rng)
    residual = residual or "rand"
    out = bytearray()
    for y in range(H):
        out.append(filters[y])
        out += _png_residuals(residual, W, rng)
    return bytes(out)


# ---------------------------------------------------------------- op 2-5 images

def _grad(i, m):
    return (i * 255) // m if m > 0 else 0


def _sparse(n, denom, rng):
    buf = bytearray(rng.randbytes(n).translate(_NONZERO_TBL))
    for i in range(n):
        if rng.randrange(denom) == 0:
            buf[i] = 0
    return bytes(buf)


def _nonzero(n, rng):
    return rng.randbytes(n).translate(_NONZERO_TBL)


def _blobs(W, H, rng):
    n = W * H
    span = max(W, H)
    raw_x = []
    raw_y = []
    amps = []
    for _ in range(rng.randint(3, 6)):
        cx = rng.uniform(0, W - 1)
        cy = rng.uniform(0, H - 1)
        s = rng.uniform(0.15, 0.6) * span + 1.0
        inv = 1.0 / (2.0 * s * s)
        raw_x.append([math.exp(-((x - cx) ** 2) * inv) for x in range(W)])
        raw_y.append([math.exp(-((y - cy) ** 2) * inv) for y in range(H)])
        amps.append(rng.uniform(0.3, 1.0))
    vals = [0.0] * n
    for gx, gy, a in zip(raw_x, raw_y, amps):
        for y in range(H):
            row = y * W
            ay = a * gy[y]
            for x in range(W):
                vals[row + x] += ay * gx[x]
    peak = max(vals) or 1.0
    noise = rng.randbytes(n)
    out = bytearray(n)
    for i in range(n):
        v = int(vals[i] * 255.0 / peak) + (noise[i] % 13) - 6
        out[i] = 0 if v < 0 else (255 if v > 255 else v)
    return bytes(out)


def make_image(kind, W, H, rng):
    """Pixel body (W*H bytes) for ops 2-5."""
    n = W * H
    if n == 0:
        return b""
    if kind == "noise":
        return rng.randbytes(n)
    if kind == "const0":
        return bytes(n)
    if kind == "const255":
        return b"\xff" * n
    if kind == "constN":
        return bytes([rng.randint(1, 254)]) * n
    if kind == "gradh":
        return bytes(_grad(x, W - 1) for _ in range(H) for x in range(W))
    if kind == "gradv":
        return bytes(_grad(y, H - 1) for y in range(H) for _ in range(W))
    if kind == "gradd":
        return bytes(_grad(x + y, W + H - 2) for y in range(H) for x in range(W))
    if kind == "checker":
        c = rng.randint(1, 9)
        return bytes(0 if ((x // c) + (y // c)) & 1 == 0 else 255
                     for y in range(H) for x in range(W))
    if kind == "blobs":
        return _blobs(W, H, rng)
    if kind.startswith("sparse"):
        return _sparse(n, int(kind[6:]), rng)
    if kind.startswith("corner"):
        corners = ((0, 0), (W - 1, 0), (0, H - 1), (W - 1, H - 1))
        cx, cy = corners[int(kind[6:])]
        buf = bytearray(_nonzero(n, rng))
        buf[cy * W + cx] = 0
        return bytes(buf)
    if kind == "centre":
        buf = bytearray(_nonzero(n, rng))
        buf[(H // 2) * W + W // 2] = 0
        return bytes(buf)
    if kind == "bigzero":
        buf = bytearray(_nonzero(n, rng))
        x0 = rng.randint(0, W // 3)
        x1 = rng.randint((2 * W) // 3, W - 1)
        y0 = rng.randint(0, H // 3)
        y1 = rng.randint((2 * H) // 3, H - 1)
        if rng.random() < 0.5:  # half-plane instead of a rectangle
            y0, y1 = 0, rng.randint(0, H - 1)
        for y in range(y0, y1 + 1):
            buf[y * W + x0:y * W + x1 + 1] = bytes(x1 - x0 + 1)
        return bytes(buf)
    if kind == "zerofree":
        return _nonzero(n, rng)
    if kind == "ext":
        return bytes(255 if rng.random() < 0.5 else 0 for _ in range(n))
    raise ValueError("unknown image kind %r" % kind)


def make_body(op, W, H, kind, rng):
    if op == 1:
        return png_body(kind, W, H, rng)
    return make_image(kind, W, H, rng)


def make_frame(op, r, W, H, kind, seed=0):
    """Encoded frame bytes (header + body), reproducible for the same arguments."""
    rng = make_rng("frame", op, r, W, H, kind, seed)
    return encode_frame(op, r, W, H, make_body(op, W, H, kind, rng))
