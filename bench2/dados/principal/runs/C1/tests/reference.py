"""Implementação de referência, direta a partir do contrato (lenta e sem otimizações)."""
import struct


def frame(op, r, w, h, body):
    return struct.pack("<BBHH", op, r, w, h) + bytes(body)


def unfilter(w, h, d):
    out, up = bytearray(), [0] * w
    for y in range(h):
        f = d[y * (w + 1)]
        res = d[y * (w + 1) + 1:(y + 1) * (w + 1)]
        cur, a, c = [], 0, 0
        for x in range(w):
            b = up[x]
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
                p = min((abs(e - a), 0, a), (abs(e - b), 1, b), (abs(e - c), 2, c))[2]
            a = (res[x] + p) & 255
            c = b
            cur.append(a)
        out += bytes(cur)
        up = cur
    return bytes(out)


def blur(w, h, d, r):
    integ = [[0] * (w + 1)]
    for y in range(h):
        s, row, prev = 0, [0], integ[-1]
        for x in range(w):
            s += d[y * w + x]
            row.append(prev[x + 1] + s)
        integ.append(row)
    out = bytearray()
    for y in range(h):
        y0, y1 = max(0, y - r), min(h, y + r + 1)
        a, b = integ[y0], integ[y1]
        for x in range(w):
            x0, x1 = max(0, x - r), min(w, x + r + 1)
            n = (y1 - y0) * (x1 - x0)
            out.append((2 * (b[x1] - b[x0] - a[x1] + a[x0]) + n) // (2 * n))
    return bytes(out)


def sobel(w, h, d):
    def p(x, y):
        return d[min(max(y, 0), h - 1) * w + min(max(x, 0), w - 1)]
    out = bytearray()
    for y in range(h):
        for x in range(w):
            gx = sum(k * (p(x + 1, y + j) - p(x - 1, y + j)) for j, k in ((-1, 1), (0, 2), (1, 1)))
            gy = sum(k * (p(x + j, y + 1) - p(x + j, y - 1)) for j, k in ((-1, 1), (0, 2), (1, 1)))
            out.append(min(255, abs(gx) + abs(gy)))
    return bytes(out)


def contrast(w, h, d, r):
    rows = []
    for y in range(h):
        line = d[y * w:(y + 1) * w]
        spans = [line[max(0, x - r):x + r + 1] for x in range(w)]
        rows.append(([max(s) for s in spans], [min(s) for s in spans]))
    out = bytearray()
    for y in range(h):
        win = rows[max(0, y - r):y + r + 1]
        hi = map(max, *(v[0] for v in win)) if len(win) > 1 else win[0][0]
        lo = map(min, *(v[1] for v in win)) if len(win) > 1 else win[0][1]
        out += bytes(a - b for a, b in zip(hi, lo))
    return bytes(out)


def distance(w, h, d):
    """Busca em largura a partir de todas as fontes."""
    dist = [None if v else 0 for v in d]
    front = [i for i, v in enumerate(d) if v == 0]
    k = 0
    while front and k < 255:
        k += 1
        nxt = []
        for i in front:
            x, y = i % w, i // w
            for ok, j in ((x > 0, i - 1), (x < w - 1, i + 1), (y > 0, i - w), (y < h - 1, i + w)):
                if ok and dist[j] is None:
                    dist[j] = k
                    nxt.append(j)
        front = nxt
    return bytes(255 if v is None else v for v in dist)


def run(op, r, w, h, d):
    return {1: lambda: unfilter(w, h, d), 2: lambda: blur(w, h, d, r),
            3: lambda: sobel(w, h, d), 4: lambda: contrast(w, h, d, r),
            5: lambda: distance(w, h, d)}[op]()
