"""Reference model for /tmp/camera (ops 1..5). Python 3 stdlib only.

Input: concatenated frames until EOF. Each frame starts with a 6-byte header:
    op u8, r u8, W u16le, H u16le
followed by the body:
    op 1       : H rows of (1 filter byte + W residuals)  -> H*(W+1) bytes
    op 2,3,4,5 : W*H pixel bytes, row-major               -> W*H bytes
Output per frame: W*H bytes.

    op 1  PNG unfiltering, 1 byte/pixel. Filters 0 none, 1 A(left), 2 B(up),
          3 floor((A+B)/2), 4 Paeth. Missing neighbours are 0.
          out = (residual + pred) & 255
    op 2  box mean over window radius r clipped to the image,
          out = floor((sum + n//2) / n)  (n = pixels in the window)
    op 3  Sobel 3x3, |Gx|+|Gy| clamped to 255, edges by coordinate clamping
    op 4  max - min over the same clipped window
    op 5  Manhattan distance to the nearest zero pixel, capped at 255
          (no zero pixel -> 255 everywhere)

Usage:
    python3 -B reference.py              run the self-check (exit 1 on failure)
    python3 -B reference.py --filter     stdin -> reference output on stdout
"""
import sys

sys.dont_write_bytecode = True

from collections import deque

INF = 1 << 30

SPEC_IN = bytes.fromhex("01 00 03 00 01 00 01 FF 02 03 05 00 04 00 01 00 07 00 02 09")
SPEC_OUT = bytes.fromhex("FF 01 04 01 00 01 02")


# ---------------------------------------------------------------- framing

def parse_frames(data):
    """Return a list of (op, r, W, H, body) tuples for the concatenated input."""
    frames = []
    pos = 0
    n = len(data)
    while pos < n:
        if n - pos < 6:
            raise ValueError("truncated frame header at offset %d" % pos)
        op = data[pos]
        r = data[pos + 1]
        W = data[pos + 2] | (data[pos + 3] << 8)
        H = data[pos + 4] | (data[pos + 5] << 8)
        pos += 6
        if op == 1:
            body_len = H * (W + 1)
        elif op in (2, 3, 4, 5):
            body_len = W * H
        else:
            raise ValueError("unknown op %d at offset %d" % (op, pos - 6))
        if pos + body_len > n:
            raise ValueError("truncated body for op %d at offset %d" % (op, pos - 6))
        frames.append((op, r, W, H, data[pos:pos + body_len]))
        pos += body_len
    return frames


def process(data):
    """Reference output for a whole input stream."""
    out = bytearray()
    for op, r, W, H, body in parse_frames(data):
        out += process_frame(op, r, W, H, body)
    return bytes(out)


def process_frame(op, r, W, H, body):
    if op == 1:
        return png_unfilter(body, W, H)
    if op == 2:
        return box_mean(body, W, H, r)
    if op == 3:
        return sobel(body, W, H)
    if op == 4:
        return range_filter(body, W, H, r)
    if op == 5:
        return dist_to_zero(body, W, H)
    raise ValueError("unknown op %d" % op)


# ---------------------------------------------------------------- op 1: PNG

def _paeth(a, b, c):
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def _predict(f, a, b, c):
    if f == 0:
        return 0
    if f == 1:
        return a
    if f == 2:
        return b
    if f == 3:
        return (a + b) >> 1
    if f == 4:
        return _paeth(a, b, c)
    raise ValueError("bad filter type %d" % f)


def png_unfilter(body, W, H):
    out = bytearray(W * H)
    prev = [0] * W  # row above; zeros for the first row
    pos = 0
    for y in range(H):
        f = body[pos]
        pos += 1
        res = body[pos:pos + W]
        pos += W
        row = [0] * W
        a = 0  # left neighbour, 0 at x == 0
        for x in range(W):
            b = prev[x]  # 0 at y == 0 because prev starts as zeros
            c = prev[x - 1] if x > 0 else 0
            v = (res[x] + _predict(f, a, b, c)) & 255
            row[x] = v
            a = v
        out[y * W:(y + 1) * W] = bytes(row)
        prev = row
    return bytes(out)


# ---------------------------------------------------------------- op 2: box mean

def box_mean(pix, W, H, r):
    """Integral image; window is [x-r, x+r] x [y-r, y+r] clipped to the image."""
    if W == 0 or H == 0:
        return b""
    stride = W + 1
    S = [0] * (stride * (H + 1))  # S[i*stride + j] = sum of rows < i, cols < j
    for y in range(H):
        rowsum = 0
        for x in range(W):
            rowsum += pix[y * W + x]
            S[(y + 1) * stride + x + 1] = S[y * stride + x + 1] + rowsum
    out = bytearray(W * H)
    for y in range(H):
        y0 = max(0, y - r)
        y1 = min(H - 1, y + r)
        for x in range(W):
            x0 = max(0, x - r)
            x1 = min(W - 1, x + r)
            s = (S[(y1 + 1) * stride + x1 + 1] - S[y0 * stride + x1 + 1]
                 - S[(y1 + 1) * stride + x0] + S[y0 * stride + x0])
            n = (y1 - y0 + 1) * (x1 - x0 + 1)
            out[y * W + x] = (s + n // 2) // n
    return bytes(out)


def brute_box_mean(pix, W, H, r):
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            s = 0
            n = 0
            for yy in range(max(0, y - r), min(H - 1, y + r) + 1):
                for xx in range(max(0, x - r), min(W - 1, x + r) + 1):
                    s += pix[yy * W + xx]
                    n += 1
            out[y * W + x] = (s + n // 2) // n
    return bytes(out)


# ---------------------------------------------------------------- op 3: Sobel

def sobel(pix, W, H):
    out = bytearray(W * H)
    for y in range(H):
        ym = max(0, y - 1)
        yp = min(H - 1, y + 1)
        for x in range(W):
            xm = max(0, x - 1)
            xp = min(W - 1, x + 1)
            # 3x3 neighbourhood, a b c = row ym; d e f = row y; g h i = row yp
            a = pix[ym * W + xm]
            b = pix[ym * W + x]
            c = pix[ym * W + xp]
            d = pix[y * W + xm]
            f = pix[y * W + xp]
            g = pix[yp * W + xm]
            h = pix[yp * W + x]
            i = pix[yp * W + xp]
            gx = (c + 2 * f + i) - (a + 2 * d + g)  # kernel rows (-1,0,1),(-2,0,2),(-1,0,1)
            gy = (g + 2 * h + i) - (a + 2 * b + c)  # transpose
            v = abs(gx) + abs(gy)
            out[y * W + x] = v if v < 255 else 255
    return bytes(out)


# ---------------------------------------------------------------- op 4: max - min

def sliding_max(vals, r):
    """out[i] = max(vals[max(0, i-r) : min(n, i+r+1)]), monotone deque, O(n)."""
    n = len(vals)
    out = [0] * n
    dq = deque()
    nxt = 0
    for i in range(n):
        hi = min(i + r, n - 1)
        while nxt <= hi:
            v = vals[nxt]
            while dq and vals[dq[-1]] <= v:
                dq.pop()
            dq.append(nxt)
            nxt += 1
        lo = i - r
        while dq[0] < lo:
            dq.popleft()
        out[i] = vals[dq[0]]
    return out


def range_filter(pix, W, H, r):
    """Separable: row pass then column pass, for max and for min (as 255 - max)."""
    if W == 0 or H == 0:
        return b""
    rowmax = []
    rowmin = []
    for y in range(H):
        row = list(pix[y * W:(y + 1) * W])
        rowmax.append(sliding_max(row, r))
        inv = sliding_max([255 - v for v in row], r)
        rowmin.append([255 - v for v in inv])
    out = bytearray(W * H)
    for x in range(W):
        colmax = sliding_max([rowmax[y][x] for y in range(H)], r)
        colmin = sliding_max([255 - rowmin[y][x] for y in range(H)], r)
        for y in range(H):
            out[y * W + x] = colmax[y] - (255 - colmin[y])
    return bytes(out)


def brute_range(pix, W, H, r):
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            vals = [pix[yy * W + xx]
                    for yy in range(max(0, y - r), min(H - 1, y + r) + 1)
                    for xx in range(max(0, x - r), min(W - 1, x + r) + 1)]
            out[y * W + x] = max(vals) - min(vals)
    return bytes(out)


# ---------------------------------------------------------------- op 5: distance

def dist_to_zero(pix, W, H):
    """Two-pass city-block distance transform (forward then backward raster)."""
    d = [0 if v == 0 else INF for v in pix]
    for y in range(H):
        for x in range(W):
            i = y * W + x
            best = d[i]
            if y > 0 and d[i - W] + 1 < best:
                best = d[i - W] + 1
            if x > 0 and d[i - 1] + 1 < best:
                best = d[i - 1] + 1
            d[i] = best
    for y in range(H - 1, -1, -1):
        for x in range(W - 1, -1, -1):
            i = y * W + x
            best = d[i]
            if y < H - 1 and d[i + W] + 1 < best:
                best = d[i + W] + 1
            if x < W - 1 and d[i + 1] + 1 < best:
                best = d[i + 1] + 1
            d[i] = best
    return bytes(v if v < 255 else 255 for v in d)


def brute_dist(pix, W, H):
    zeros = [(x, y) for y in range(H) for x in range(W) if pix[y * W + x] == 0]
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            if not zeros:
                out[y * W + x] = 255
                continue
            best = min(abs(x - zx) + abs(y - zy) for zx, zy in zeros)
            out[y * W + x] = best if best < 255 else 255
    return bytes(out)


# ---------------------------------------------------------------- self-check

def _rand_pixels(rng, W, H):
    """Small random images with a mix of zero densities, including all-255 and zero-free."""
    n = W * H
    mode = rng.randrange(6)
    if mode == 0:
        return bytes([255]) * n
    if mode == 1:
        return bytes(rng.randrange(256) for _ in range(n))
    if mode == 2:
        return bytes(rng.randint(1, 255) for _ in range(n))
    p = (0.02, 0.1, 0.4, 0.8)[mode - 3]
    return bytes(0 if rng.random() < p else rng.randint(1, 255) for _ in range(n))


def _png_encode(pix, W, H, rng):
    """Forward PNG filter used only to test that unfilter inverts it."""
    body = bytearray()
    for y in range(H):
        f = rng.randrange(5)
        body.append(f)
        for x in range(W):
            a = pix[y * W + x - 1] if x > 0 else 0
            b = pix[(y - 1) * W + x] if y > 0 else 0
            c = pix[(y - 1) * W + x - 1] if (x > 0 and y > 0) else 0
            body.append((pix[y * W + x] - _predict(f, a, b, c)) & 255)
    return bytes(body)


def selfcheck(iterations=400):
    # 1. spec example
    got = process(SPEC_IN)
    assert got == SPEC_OUT, "spec example: got %s" % got.hex(" ")
    assert process(b"") == b"", "empty input must give empty output"

    # 2. Paeth predictor, hand values
    assert _paeth(10, 20, 15) == 15   # p=15, closest to C
    assert _paeth(5, 5, 9) == 5       # p=1, closest to A (4 vs 4 vs 8)
    assert _paeth(0, 0, 0) == 0
    assert _paeth(7, 3, 7) == 3       # p=3, closest to B (pb=0)

    # 3. Sobel on a constant image (replicated borders) is zero
    assert sobel(bytes([10]) * 9, 3, 3) == bytes(9)
    # 4. Sobel on a step: columns 0,1 = 0, column 2 = 10
    step = bytes([0, 0, 10] * 3)
    assert sobel(step, 3, 3)[4] == 40  # centre: gx = 10+20+10 = 40, gy = 0

    rng = _Rng(12345)
    for _ in range(iterations):
        W = rng.randint(1, 9)
        H = rng.randint(1, 9)
        r = rng.randint(0, 12)
        pix = _rand_pixels(rng, W, H)

        # op 2 / op 4 / op 5: fast versus brute force from the definition
        bm = box_mean(pix, W, H, r)
        assert bm == brute_box_mean(pix, W, H, r), ("box_mean", W, H, r, pix.hex())
        rg = range_filter(pix, W, H, r)
        assert rg == brute_range(pix, W, H, r), ("range", W, H, r, pix.hex())
        dt = dist_to_zero(pix, W, H)
        assert dt == brute_dist(pix, W, H), ("dist", W, H, pix.hex())

        # radius 0 is the identity for the box mean and gives 0 for range
        assert box_mean(pix, W, H, 0) == pix
        assert range_filter(pix, W, H, 0) == bytes(W * H)

        # op 1: unfiltering inverts a forward PNG filter
        body = _png_encode(pix, W, H, rng)
        assert png_unfilter(body, W, H) == pix, ("png roundtrip", W, H)

        # op 3 output is always in range
        assert all(v <= 255 for v in sobel(pix, W, H))

    # 5. A few larger random frames through the stream interface (sliding windows)
    W, H = 37, 23
    pix = _rand_pixels(rng, W, H)
    for r in (0, 1, 5, 40):
        assert range_filter(pix, W, H, r) == brute_range(pix, W, H, r), ("big range", r)
        assert box_mean(pix, W, H, r) == brute_box_mean(pix, W, H, r), ("big box", r)
    assert dist_to_zero(pix, W, H) == brute_dist(pix, W, H)
    return True


class _Rng:
    """Tiny deterministic LCG so the self-check does not depend on the random module."""

    def __init__(self, seed):
        self.s = seed & 0xFFFFFFFF

    def _next(self):
        self.s = (self.s * 1103515245 + 12345) & 0x7FFFFFFF
        return self.s

    def randrange(self, n):
        return self._next() % n

    def randint(self, a, b):
        return a + self._next() % (b - a + 1)

    def random(self):
        return self._next() / 0x80000000


def main(argv):
    if "--filter" in argv:
        data = sys.stdin.buffer.read()
        sys.stdout.buffer.write(process(data))
        sys.stdout.buffer.flush()
        return 0
    try:
        selfcheck()
    except AssertionError as e:
        print("reference self-check FAILED: %s" % (e,), file=sys.stderr)
        return 1
    print("reference self-check OK")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
