"""Versoes ingenuas, direto da definicao do enunciado.

Laços duplos sobre a janela, Sobel por kernel explicito e distancia por
todas as fontes. Lentas de proposito: servem so para validar o oraculo
(referencia.nim) em imagens minusculas. Nao compartilham codigo com ele.
"""
import struct


def _paeth(a, b, c):
    p = a + b - c
    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def png(w, h, corpo):
    out = [[0] * w for _ in range(h)]
    pos = 0
    for y in range(h):
        f = corpo[pos]
        pos += 1
        for x in range(w):
            res = corpo[pos + x]
            a = out[y][x - 1] if x > 0 else 0
            b = out[y - 1][x] if y > 0 else 0
            c = out[y - 1][x - 1] if (x > 0 and y > 0) else 0
            if f == 0:
                pred = 0
            elif f == 1:
                pred = a
            elif f == 2:
                pred = b
            elif f == 3:
                pred = (a + b) // 2
            elif f == 4:
                pred = _paeth(a, b, c)
            else:
                raise ValueError("filtro invalido %d" % f)
            out[y][x] = (res + pred) % 256
        pos += w
    return bytes(v for linha in out for v in linha)


def media(r, w, h, img):
    saida = []
    for y in range(h):
        for x in range(w):
            s = 0
            n = 0
            for yy in range(max(0, y - r), min(h - 1, y + r) + 1):
                for xx in range(max(0, x - r), min(w - 1, x + r) + 1):
                    s += img[yy][xx]
                    n += 1
            saida.append((2 * s + n) // (2 * n))
    return bytes(saida)


def sobel(w, h, img):
    def px(x, y):
        return img[min(max(y, 0), h - 1)][min(max(x, 0), w - 1)]

    kx = [[-1, 0, 1], [-2, 0, 2], [-1, 0, 1]]
    ky = [[-1, -2, -1], [0, 0, 0], [1, 2, 1]]
    saida = []
    for y in range(h):
        for x in range(w):
            gx = 0
            gy = 0
            for j in range(3):
                for i in range(3):
                    v = px(x + i - 1, y + j - 1)
                    gx += kx[j][i] * v
                    gy += ky[j][i] * v
            saida.append(min(255, abs(gx) + abs(gy)))
    return bytes(saida)


def maxmin(r, w, h, img):
    saida = []
    for y in range(h):
        for x in range(w):
            vals = [img[yy][xx]
                    for yy in range(max(0, y - r), min(h - 1, y + r) + 1)
                    for xx in range(max(0, x - r), min(w - 1, x + r) + 1)]
            saida.append(max(vals) - min(vals))
    return bytes(saida)


def manhattan(w, h, img):
    zeros = [(y, x) for y in range(h) for x in range(w) if img[y][x] == 0]
    saida = []
    for y in range(h):
        for x in range(w):
            if not zeros:
                d = 255
            else:
                d = min(abs(y - zy) + abs(x - zx) for zy, zx in zeros)
            saida.append(min(255, d))
    return bytes(saida)


def processar(op, r, w, h, corpo):
    """Saida (W*H bytes) de um quadro. corpo: bytes do quadro (sem cabecalho)."""
    if op == 1:
        return png(w, h, corpo)
    img = [list(corpo[y * w:(y + 1) * w]) for y in range(h)]
    if op == 2:
        return media(r, w, h, img)
    if op == 3:
        return sobel(w, h, img)
    if op == 4:
        return maxmin(r, w, h, img)
    if op == 5:
        return manhattan(w, h, img)
    raise ValueError("op invalida %d" % op)


def processar_entrada(entrada):
    """Processa uma entrada completa (quadros concatenados)."""
    saida = []
    pos = 0
    while pos < len(entrada):
        op, r = entrada[pos], entrada[pos + 1]
        w, h = struct.unpack_from("<HH", entrada, pos + 2)
        pos += 6
        tam = h * (w + 1) if op == 1 else w * h
        saida.append(processar(op, r, w, h, entrada[pos:pos + tam]))
        pos += tam
    return b"".join(saida)
