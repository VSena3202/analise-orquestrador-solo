"""Gerador determinístico de quadros sintéticos e modelo de referência ingênuo."""
import random
import struct


def pattern(rng, kind, w, h):
    n = w * h
    if kind == "noise":
        return rng.randbytes(n)
    if kind == "flat":
        return bytes([rng.randrange(256)]) * n
    if kind == "zeros":
        return bytes(n)
    if kind == "white":
        return b"\xff" * n
    if kind == "binary":
        return bytes(b & 1 and 255 for b in rng.randbytes(n))
    if kind == "gradient":
        a, b = rng.randrange(1, 5), rng.randrange(1, 5)
        return bytes((x * a + y * b) & 255 for y in range(h) for x in range(w))
    if kind == "blocks":
        s = rng.choice([3, 17, 64, 130, 200])
        c = [rng.choice([0, 255, rng.randrange(256)]) for _ in range(997)]
        return b"".join(
            bytes(c[((y // s) * 31 + x // s) % 997] for x in range(w)) for y in range(h)
        )
    if kind == "bands":
        s = rng.choice([40, 64, 127, 128, 150])
        return b"".join(bytes([255 * (y // s & 1)]) * w for y in range(h))
    if kind == "smooth":
        out = bytearray(n)
        v = 128
        for i, d in enumerate(rng.randbytes(n)):
            v = max(0, min(255, v + d % 9 - 4))
            out[i] = v
        return bytes(out)
    if kind.startswith("sparse"):  # fração de zeros
        p = float(kind[6:])
        out = bytearray(b % 255 + 1 for b in rng.randbytes(n))
        for _ in range(round(n * p)):
            out[rng.randrange(n)] = 0
        return bytes(out)
    raise ValueError(kind)


KINDS = ["noise", "flat", "zeros", "white", "binary", "gradient", "blocks", "bands",
         "smooth", "sparse0", "sparse0.0001", "sparse0.002", "sparse0.02",
         "sparse0.1", "sparse0.5"]


def frame(rng, op, r, w, h, kind, filters=(0, 1, 2, 3, 4)):
    body = pattern(rng, kind, w, h)
    if op == 1:
        body = b"".join(
            bytes([rng.choice(filters)]) + body[y * w:(y + 1) * w] for y in range(h))
    return struct.pack("<BBHH", op, r, w, h) + body


def reference(data):
    """Tradução literal do enunciado, sem otimização."""
    out = bytearray()
    pos = 0
    while pos < len(data):
        op, r, w, h = struct.unpack_from("<BBHH", data, pos)
        pos += 6
        size = w * h + (h if op == 1 else 0)
        out += OPS[op](data[pos:pos + size], w, h, r)
        pos += size
    return bytes(out)


def ref_unfilter(d, w, h, _):
    out = bytearray()
    up = bytes(w)
    for y in range(h):
        f = d[y * (w + 1)]
        row = bytearray()
        for x in range(w):
            a = row[x - 1] if x else 0
            b = up[x]
            c = up[x - 1] if x else 0
            if f == 4:
                p = a + b - c
                pred = min((abs(p - a), 0, a), (abs(p - b), 1, b), (abs(p - c), 2, c))[2]
            else:
                pred = (0, a, b, (a + b) // 2)[f]
            row.append((d[y * (w + 1) + 1 + x] + pred) & 255)
        out += row
        up = row
    return out


def ref_blur(d, w, h, r):
    integral = [[0] * (w + 1)]
    for y in range(h):
        s, row, up = 0, [0], integral[-1]
        for x in range(w):
            s += d[y * w + x]
            row.append(s + up[x + 1])
        integral.append(row)
    out = bytearray()
    for y in range(h):
        y0, y1 = max(0, y - r), min(h, y + r + 1)
        top, bot = integral[y0], integral[y1]
        for x in range(w):
            x0, x1 = max(0, x - r), min(w, x + r + 1)
            n = (y1 - y0) * (x1 - x0)
            s = bot[x1] - bot[x0] - top[x1] + top[x0]
            out.append((2 * s + n) // (2 * n))
    return out


def ref_sobel(d, w, h, _):
    out = bytearray()
    for y in range(h):
        t, m, b = (d[min(max(v, 0), h - 1) * w:][:w] for v in (y - 1, y, y + 1))
        for x in range(w):
            l, r = max(x - 1, 0), min(x + 1, w - 1)
            gx = t[r] - t[l] + 2 * (m[r] - m[l]) + b[r] - b[l]
            gy = b[l] - t[l] + 2 * (b[x] - t[x]) + b[r] - t[r]
            out.append(min(255, abs(gx) + abs(gy)))
    return out


def ref_contrast(d, w, h, r):
    rows = []
    for y in range(h):
        row = d[y * w:(y + 1) * w]
        spans = [row[max(0, x - r):x + r + 1] for x in range(w)]
        rows.append((bytes(map(max, spans)), bytes(map(min, spans))))
    hi = [bytes(x) for x in zip(*(a for a, _ in rows))]
    lo = [bytes(x) for x in zip(*(b for _, b in rows))]
    out = bytearray()
    for y in range(h):
        y0, y1 = max(0, y - r), y + r + 1
        out += bytes(max(hi[x][y0:y1]) - min(lo[x][y0:y1]) for x in range(w))
    return out


def ref_distance(d, w, h, _):
    # Distância por colunas e depois mínimo exato por linha (independente do
    # método de varredura do programa).
    inf = 10 ** 6
    col = [[inf] * w for _ in range(h)]
    for x in range(w):
        for ys in (range(h), range(h - 1, -1, -1)):
            last = inf
            for y in ys:
                last = 0 if d[y * w + x] == 0 else last + 1
                col[y][x] = min(col[y][x], last)
    out = bytearray()
    for y in range(h):
        g = col[y]
        a = [g[x] - x for x in range(w)]
        b = [g[x] + x for x in range(w)]
        for x in range(1, w):
            a[x] = min(a[x], a[x - 1])
        for x in range(w - 2, -1, -1):
            b[x] = min(b[x], b[x + 1])
        out += bytes(min(255, a[x] + x, b[x] - x) for x in range(w))
    return out


OPS = {1: ref_unfilter, 2: ref_blur, 3: ref_sobel, 4: ref_contrast, 5: ref_distance}
