"""Implementação de referência, direta e independente dos truques do programa."""


def unfilter(w, h, body):
    out = bytearray()
    prev = bytes(w)
    for y in range(h):
        f = body[y * (w + 1)]
        src = body[y * (w + 1) + 1:(y + 1) * (w + 1)]
        cur = bytearray(w)
        a = c = 0
        for x in range(w):
            b = prev[x]
            if f == 0:
                p = 0
            elif f == 1:
                p = a
            elif f == 2:
                p = b
            elif f == 3:
                p = (a + b) // 2
            else:
                e = a + b - c
                pa, pb, pc = abs(e - a), abs(e - b), abs(e - c)
                p = a if pa <= pb and pa <= pc else b if pb <= pc else c
            a = cur[x] = (src[x] + p) & 255
            c = b
        out += cur
        prev = cur
    return bytes(out)


def smooth(w, h, r, px):
    col = [0] * w
    out = bytearray()
    for y in range(min(r, h)):
        for x in range(w):
            col[x] += px[y * w + x]
    for y in range(h):
        if y + r < h:
            row = px[(y + r) * w:(y + r + 1) * w]
            col = [c + v for c, v in zip(col, row)]
        if y - r - 1 >= 0:
            row = px[(y - r - 1) * w:(y - r) * w]
            col = [c - v for c, v in zip(col, row)]
        rows = min(h - 1, y + r) - max(0, y - r) + 1
        acc = [0]
        for c in col:
            acc.append(acc[-1] + c)
        for x in range(w):
            lo, hi = max(0, x - r), min(w, x + r + 1)
            n = rows * (hi - lo)
            out.append((2 * (acc[hi] - acc[lo]) + n) // (2 * n))
    return bytes(out)


def sobel(w, h, px):
    out = bytearray()
    for y in range(h):
        a, b, c = (px[k * w:(k + 1) * w] for k in (max(y - 1, 0), y, min(y + 1, h - 1)))
        for x in range(w):
            l, r = max(x - 1, 0), min(x + 1, w - 1)
            gx = a[r] + 2 * b[r] + c[r] - a[l] - 2 * b[l] - c[l]
            gy = c[l] + 2 * c[x] + c[r] - a[l] - 2 * a[x] - a[r]
            out.append(min(255, abs(gx) + abs(gy)))
    return bytes(out)


def contrast(w, h, r, px):
    los, his = [], []
    for y in range(h):
        row = px[y * w:(y + 1) * w]
        los.append([min(row[max(0, x - r):x + r + 1]) for x in range(w)])
        his.append([max(row[max(0, x - r):x + r + 1]) for x in range(w)])
    out = bytearray()
    for y in range(h):
        y0, y1 = max(0, y - r), min(h, y + r + 1)
        lo = map(min, zip(*los[y0:y1]))
        hi = map(max, zip(*his[y0:y1]))
        out += bytes(b - a for a, b in zip(lo, hi))
    return bytes(out)


def distance(w, h, px):
    inf = 1 << 20
    d = [0 if v == 0 else inf for v in px]
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if x: d[i] = min(d[i], d[i - 1] + 1)
            if y: d[i] = min(d[i], d[i - w] + 1)
    for y in reversed(range(h)):
        for x in reversed(range(w)):
            i = y * w + x
            if x + 1 < w: d[i] = min(d[i], d[i + 1] + 1)
            if y + 1 < h: d[i] = min(d[i], d[i + w] + 1)
    return bytes(min(v, 255) for v in d)


def run(op, r, w, h, body):
    if op == 1: return unfilter(w, h, body)
    if op == 2: return smooth(w, h, r, body)
    if op == 3: return sobel(w, h, body)
    if op == 4: return contrast(w, h, r, body)
    return distance(w, h, body)
