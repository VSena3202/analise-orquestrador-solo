"""Referencia em Python puro (somente stdlib) para o programa /tmp/camera.

Formato de entrada: quadros concatenados. Cabecalho de 6 bytes:
  op u8 (1..5), r u8 (0..63, usado so em 2 e 4), W u16LE, H u16LE (1..2048).
Corpo: W*H bytes; para op 1, H linhas de (filtro u8 + W residuos).
Saida: W*H bytes por quadro, concatenados.

process(batch) usa algoritmos rapidos. Os brute_* sao a definicao direta,
usadas somente por selfcheck() em imagens minusculas.
"""
import random
import struct
from itertools import accumulate

HDR = struct.Struct('<BBHH')
INF = 1 << 30


def frames(batch):
    """Gera (op, r, W, H, corpo) de cada quadro, validando o formato."""
    n = len(batch)
    pos = 0
    while pos < n:
        if n - pos < HDR.size:
            raise ValueError(f'cabecalho truncado no byte {pos}')
        op, r, W, H = HDR.unpack_from(batch, pos)
        if not 1 <= op <= 5:
            raise ValueError(f'op invalido {op} no byte {pos}')
        if not (1 <= W <= 2048 and 1 <= H <= 2048):
            raise ValueError(f'dimensoes invalidas {W}x{H} no byte {pos}')
        if op in (2, 4) and r > 63:
            raise ValueError(f'raio invalido {r} no byte {pos}')
        pos += HDR.size
        size = H * (W + 1) if op == 1 else W * H
        if n - pos < size:
            raise ValueError(f'corpo truncado no byte {pos}')
        yield op, r, W, H, batch[pos:pos + size]
        pos += size


# ---------------------------------------------------------------- rapidos

def unfilter(body, W, H):
    """Op 1: desfiltro PNG 8 bits. Ausente (fora da imagem) vale 0."""
    out = bytearray(W * H)
    stride = W + 1
    prev = [0] * W
    for y in range(H):
        base = y * stride
        f = body[base]
        res = body[base + 1:base + stride]
        if f == 0:
            cur = list(res)
        elif f == 1:
            cur = list(accumulate(res, lambda a, b: (a + b) & 255))
        elif f == 2:
            cur = [(r + b) & 255 for r, b in zip(res, prev)]
        elif f == 3:
            cur = [0] * W
            a = 0
            for x in range(W):
                a = (res[x] + ((a + prev[x]) >> 1)) & 255
                cur[x] = a
        elif f == 4:
            cur = [0] * W
            a = 0
            c = 0
            for x in range(W):
                b = prev[x]
                p = a + b - c
                pa = abs(p - a)
                pb = abs(p - b)
                pc = abs(p - c)
                if pa <= pb and pa <= pc:
                    pr = a
                elif pb <= pc:
                    pr = b
                else:
                    pr = c
                a = (res[x] + pr) & 255
                cur[x] = a
                c = b
        else:
            raise ValueError(f'filtro invalido {f}')
        out[y * W:(y + 1) * W] = bytes(cur)
        prev = cur
    return bytes(out)


def mean_window(img, W, H, r):
    """Op 2: media da janela (raio r, recortada), arredondada para cima na metade."""
    if r == 0:
        return bytes(img)
    # P[y][x] = soma das linhas < y e colunas < x (imagem integral).
    P = [[0] * (W + 1)]
    for y in range(H):
        pref = list(accumulate(img[y * W:(y + 1) * W], initial=0))
        P.append([a + b for a, b in zip(P[-1], pref)])
    X0 = [max(0, x - r) for x in range(W)]
    X1 = [min(W - 1, x + r) + 1 for x in range(W)]
    NX = [b - a for a, b in zip(X0, X1)]
    out = bytearray(W * H)
    for y in range(H):
        y0 = max(0, y - r)
        y1 = min(H - 1, y + r) + 1
        ny = y1 - y0
        top = P[y0]
        bot = P[y1]
        D = [b - t for b, t in zip(bot, top)]
        out[y * W:(y + 1) * W] = bytes(
            [(2 * (D[b] - D[a]) + nx * ny) // (2 * nx * ny)
             for a, b, nx in zip(X0, X1, NX)])
    return bytes(out)


def sobel(img, W, H):
    """Op 3: min(255, |Gx| + |Gy|) com borda replicada."""
    out = bytearray(W * H)
    rows = [img[y * W:(y + 1) * W] for y in range(H)]

    def pad(row):
        return [row[0]] + list(row) + [row[-1]]

    for y in range(H):
        A = pad(rows[max(y - 1, 0)])
        B = pad(rows[y])
        C = pad(rows[min(y + 1, H - 1)])
        a0, a1, a2 = A[:W], A[1:W + 1], A[2:W + 2]
        b0, b2 = B[:W], B[2:W + 2]
        c0, c1, c2 = C[:W], C[1:W + 1], C[2:W + 2]
        out[y * W:(y + 1) * W] = bytes([
            min(255, abs((x2 - x0) + 2 * (y2 - y0) + (z2 - z0))
                + abs((z0 + 2 * z1 + z2) - (x0 + 2 * x1 + x2)))
            for x0, x1, x2, y0, y2, z0, z1, z2
            in zip(a0, a1, a2, b0, b2, c0, c1, c2)])
    return bytes(out)


def _sliding(line, r, fn, sent):
    """Max/min sobre [i-r, i+r] recortado (van Herk / Gil-Werman).

    Sentinela `sent` (neutro para fn) preenche fora da linha."""
    if r == 0:
        return list(line)
    k = 2 * r + 1
    L = len(line)
    p = [sent] * r + list(line) + [sent] * r
    p += [sent] * ((-len(p)) % k)
    g = []
    h = []
    for b in range(0, len(p), k):
        blk = p[b:b + k]
        g.extend(accumulate(blk, fn))
        hb = list(accumulate(reversed(blk), fn))
        hb.reverse()
        h.extend(hb)
    return list(map(fn, h[:L], g[k - 1:k - 1 + L]))


def range_window(img, W, H, r):
    """Op 4: max - min na janela (raio r, recortada)."""
    if r == 0:
        return bytes(W * H)
    rows = [img[y * W:(y + 1) * W] for y in range(H)]
    hmax = [_sliding(row, r, max, -1) for row in rows]
    hmin = [_sliding(row, r, min, 256) for row in rows]
    vmax = [_sliding(col, r, max, -1) for col in zip(*hmax)]
    vmin = [_sliding(col, r, min, 256) for col in zip(*hmin)]
    out = bytearray(W * H)
    for y, (mx, mn) in enumerate(zip(zip(*vmax), zip(*vmin))):
        out[y * W:(y + 1) * W] = bytes([a - b for a, b in zip(mx, mn)])
    return bytes(out)


def _step(a, b):
    return min(a + 1, b)


def dist_zero(img, W, H):
    """Op 5: distancia Manhattan ao zero mais proximo, saturada em 255 (2 passadas)."""
    d = [[0 if v == 0 else INF for v in img[y * W:(y + 1) * W]] for y in range(H)]
    prev = None
    for y in range(H):
        cur = d[y]
        v = cur if prev is None else [min(c, p + 1) for c, p in zip(cur, prev)]
        prev = d[y] = list(accumulate(v, _step))
    nxt = None
    for y in range(H - 1, -1, -1):
        cur = d[y]
        v = cur if nxt is None else [min(c, n + 1) for c, n in zip(cur, nxt)]
        row = list(accumulate(reversed(v), _step))
        row.reverse()
        nxt = d[y] = row
    return bytes([x if x < 255 else 255 for row in d for x in row])


OPS = {
    1: lambda body, W, H, r: unfilter(body, W, H),
    2: lambda body, W, H, r: mean_window(body, W, H, r),
    3: lambda body, W, H, r: sobel(body, W, H),
    4: lambda body, W, H, r: range_window(body, W, H, r),
    5: lambda body, W, H, r: dist_zero(body, W, H),
}


def process(batch):
    """Processa todos os quadros de um lote e concatena as saidas."""
    return b''.join(OPS[op](body, W, H, r) for op, r, W, H, body in frames(batch))


# ------------------------------------------------------- forca bruta

def brute_unfilter(body, W, H):
    stride = W + 1
    rec = {}

    def val(x, y):
        if x < 0 or y < 0:
            return 0
        if (x, y) not in rec:
            f = body[y * stride]
            res = body[y * stride + 1 + x]
            A = val(x - 1, y)
            B = val(x, y - 1)
            C = val(x - 1, y - 1)
            if f == 0:
                pred = 0
            elif f == 1:
                pred = A
            elif f == 2:
                pred = B
            elif f == 3:
                pred = (A + B) // 2
            else:
                p = A + B - C
                pa, pb, pc = abs(p - A), abs(p - B), abs(p - C)
                if pa <= pb and pa <= pc:
                    pred = A
                elif pb <= pc:
                    pred = B
                else:
                    pred = C
            rec[(x, y)] = (res + pred) & 255
        return rec[(x, y)]

    return bytes(val(x, y) for y in range(H) for x in range(W))


def brute_mean(img, W, H, r):
    out = []
    for y in range(H):
        for x in range(W):
            vals = [img[yy * W + xx]
                    for yy in range(max(0, y - r), min(H, y + r + 1))
                    for xx in range(max(0, x - r), min(W, x + r + 1))]
            n = len(vals)
            out.append((2 * sum(vals) + n) // (2 * n))
    return bytes(out)


def brute_sobel(img, W, H):
    KX = [[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]]
    KY = [[-1, -2, -1], [0, 0, 0], [1, 2, 1]]

    def get(x, y):
        x = min(max(x, 0), W - 1)
        y = min(max(y, 0), H - 1)
        return img[y * W + x]

    out = []
    for y in range(H):
        for x in range(W):
            gx = sum(KX[j][i] * get(x + i - 1, y + j - 1) for j in range(3) for i in range(3))
            gy = sum(KY[j][i] * get(x + i - 1, y + j - 1) for j in range(3) for i in range(3))
            out.append(min(255, abs(gx) + abs(gy)))
    return bytes(out)


def brute_range(img, W, H, r):
    out = []
    for y in range(H):
        for x in range(W):
            vals = [img[yy * W + xx]
                    for yy in range(max(0, y - r), min(H, y + r + 1))
                    for xx in range(max(0, x - r), min(W, x + r + 1))]
            out.append(max(vals) - min(vals))
    return bytes(out)


def brute_dist(img, W, H):
    zeros = [(x, y) for y in range(H) for x in range(W) if img[y * W + x] == 0]
    out = []
    for y in range(H):
        for x in range(W):
            if not zeros:
                out.append(255)
            else:
                out.append(min(255, min(abs(x - a) + abs(y - b) for a, b in zeros)))
    return bytes(out)


BRUTE = {
    1: lambda body, W, H, r: brute_unfilter(body, W, H),
    2: lambda body, W, H, r: brute_mean(body, W, H, r),
    3: lambda body, W, H, r: brute_sobel(body, W, H),
    4: lambda body, W, H, r: brute_range(body, W, H, r),
    5: lambda body, W, H, r: brute_dist(body, W, H),
}


def brute_process(batch):
    return b''.join(BRUTE[op](body, W, H, r) for op, r, W, H, body in frames(batch))


# ------------------------------------------------------- autoconferencia

def _random_frame(rng, op, W, H, r):
    n = W * H
    density = rng.choice((0.0, 0.05, 0.3, 0.7, 1.0))
    small = rng.random() < 0.3
    if op == 1:
        body = bytearray()
        for _ in range(H):
            body.append(rng.randrange(5))
            body += bytes(rng.randrange(256) for _ in range(W))
        return HDR.pack(op, 0, W, H) + bytes(body)
    vals = (0, 1, 2, 3) if small else None
    img = bytearray()
    for _ in range(n):
        if rng.random() < density:
            img.append(0)
        elif vals is not None:
            img.append(rng.choice((1, 2, 3, 255)))
        else:
            img.append(rng.randrange(1, 256))
    return HDR.pack(op, r if op in (2, 4) else 0, W, H) + bytes(img)


def selfcheck(trials=600, seed=12345):
    """Compara process() com brute_process() em imagens minusculas."""
    assert process(bytes.fromhex('010003000100' '01FF0203' '050004000100' '07000209')) == \
        bytes.fromhex('FF010401000102')
    assert mean_window(bytes([0, 1]), 2, 1, 1) == bytes([1, 1])  # empate sobe
    assert unfilter(bytes([4, 10, 0, 0, 0]), 1, 1) == bytes([10])  # paeth sem vizinhos
    rng = random.Random(seed)
    checked = 0
    for t in range(trials):
        nframes = 1 + (t % 3)
        parts = []
        for _ in range(nframes):
            op = rng.randint(1, 5)
            W = rng.randint(1, 12)
            H = rng.randint(1, 12)
            r = rng.randint(0, 13)
            parts.append(_random_frame(rng, op, W, H, r))
        batch = b''.join(parts)
        fast = process(batch)
        slow = brute_process(batch)
        if fast != slow:
            raise AssertionError(f'referencia divergente da forca bruta no caso {t}')
        checked += nframes
    return checked


if __name__ == '__main__':
    print(f'selfcheck ok: {selfcheck()} quadros conferidos contra a forca bruta')
