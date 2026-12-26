"""Implementação de referência, direta a partir do contrato e independente do Nim."""
import struct


def frame(op, r, w, h, body):
    return struct.pack("<BBHH", op, r, w, h) + bytes(body)


def reconstruct(w, h, body):
    out, up, p = bytearray(), [0] * w, 0
    for _ in range(h):
        f = body[p]
        row, a, c = [], 0, 0
        for x in range(w):
            b = up[x]
            if f == 0:
                k = 0
            elif f == 1:
                k = a
            elif f == 2:
                k = b
            elif f == 3:
                k = (a + b) // 2
            else:
                e = a + b - c
                k = min((abs(e - a), 0, a), (abs(e - b), 1, b), (abs(e - c), 2, c))[2]
            a = (body[p + 1 + x] + k) & 255
            c = b
            row.append(a)
        p += w + 1
        out += bytes(row)
        up = row
    return out


def smooth(w, h, r, px):
    # Tabela de somas acumuladas; empates para cima.
    sat = [[0] * (w + 1)]
    for y in range(h):
        s, prev, cur = 0, sat[-1], [0]
        for x in range(w):
            s += px[y * w + x]
            cur.append(prev[x + 1] + s)
        sat.append(cur)
    out = bytearray()
    for y in range(h):
        a, b = sat[max(0, y - r)], sat[min(h, y + r + 1)]
        ny = min(h, y + r + 1) - max(0, y - r)
        for x in range(w):
            u, v = max(0, x - r), min(w, x + r + 1)
            n = ny * (v - u)
            out.append((2 * (b[v] - b[u] - a[v] + a[u]) + n) // (2 * n))
    return out


def contour(w, h, px):
    out = bytearray()
    for y in range(h):
        rows = [px[k * w:(k + 1) * w] for k in (max(y - 1, 0), y, min(y + 1, h - 1))]
        t, m, d = rows
        for x in range(w):
            l, r = max(x - 1, 0), min(x + 1, w - 1)
            gx = t[r] - t[l] + 2 * (m[r] - m[l]) + d[r] - d[l]
            gy = d[l] + 2 * d[x] + d[r] - t[l] - 2 * t[x] - t[r]
            out.append(min(255, abs(gx) + abs(gy)))
    return out


def _slide(line, r, f):
    # Força bruta por fatias; suficiente para testes.
    return [f(line[max(0, i - r):i + r + 1]) for i in range(len(line))]


def contrast(w, h, r, px):
    planes = []
    for f in (max, min):
        rows = [_slide(px[y * w:(y + 1) * w], r, f) for y in range(h)]
        cols = [_slide(c, r, f) for c in zip(*rows)]
        planes.append(zip(*cols))
    out = bytearray()
    for hi, lo in zip(*planes):
        out += bytes(a - b for a, b in zip(hi, lo))
    return out


def distance(w, h, px):
    inf = 10 ** 6
    d = [[0 if px[y * w + x] == 0 else inf for x in range(w)] for y in range(h)]
    for ys, xs, s in ((range(h), range(w), -1),
                      (range(h - 1, -1, -1), range(w - 1, -1, -1), 1)):
        for y in ys:
            for x in xs:
                v = d[y][x]
                if 0 <= y + s < h:
                    v = min(v, d[y + s][x] + 1)
                if 0 <= x + s < w:
                    v = min(v, d[y][x + s] + 1)
                d[y][x] = v
    return bytearray(min(255, v) for row in d for v in row)


def run(data):
    out, p = bytearray(), 0
    while p < len(data):
        op, r, w, h = struct.unpack_from("<BBHH", data, p)
        p += 6
        n = (w + 1) * h if op == 1 else w * h
        px = data[p:p + n]
        p += n
        out += {1: lambda: reconstruct(w, h, px), 2: lambda: smooth(w, h, r, px),
                3: lambda: contour(w, h, px), 4: lambda: contrast(w, h, r, px),
                5: lambda: distance(w, h, px)}[op]()
    return bytes(out)
