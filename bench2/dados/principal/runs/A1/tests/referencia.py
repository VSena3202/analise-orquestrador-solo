"""Implementação de referência, direta e em inteiros, sem dependências externas."""


def reconstrucao(w, h, body):
    out = bytearray()
    prev = [0] * w
    p = 0
    for _ in range(h):
        f = body[p]
        res = body[p + 1:p + 1 + w]
        p += 1 + w
        cur = [0] * w
        a = c = 0
        for x in range(w):
            b = prev[x]
            if f == 0:
                q = 0
            elif f == 1:
                q = a
            elif f == 2:
                q = b
            elif f == 3:
                q = (a + b) // 2
            else:
                e = a + b - c
                pa, pb, pc = abs(e - a), abs(e - b), abs(e - c)
                q = a if pa <= pb and pa <= pc else b if pb <= pc else c
            a = (res[x] + q) & 255
            c = b
            cur[x] = a
        out += bytes(cur)
        prev = cur
    return bytes(out)


def suavizacao(w, h, r, px):
    """Média com empate para cima, por tabela de somas acumuladas."""
    integral = [[0] * (w + 1)]
    for y in range(h):
        acc, up, row = 0, integral[-1], [0]
        for x, v in enumerate(px[y * w:y * w + w]):
            acc += v
            row.append(acc + up[x + 1])
        integral.append(row)
    lims = [(max(0, x - r), min(w, x + r + 1)) for x in range(w)]
    out = bytearray()
    for y in range(h):
        y0, y1 = max(0, y - r), min(h, y + r + 1)
        t, b, ny = integral[y0], integral[y1], y1 - y0
        for x0, x1 in lims:
            n = ny * (x1 - x0)
            s = b[x1] - b[x0] - t[x1] + t[x0]
            out.append((2 * s + n) // (2 * n))
    return bytes(out)


def contorno(w, h, px):
    """Sobel com replicação da borda."""
    out = bytearray()
    for y in range(h):
        a = px[max(0, y - 1) * w:][:w]
        b = px[y * w:][:w]
        c = px[min(h - 1, y + 1) * w:][:w]
        for x in range(w):
            l, r = max(0, x - 1), min(w - 1, x + 1)
            gx = a[r] - a[l] + 2 * (b[r] - b[l]) + c[r] - c[l]
            gy = c[l] + 2 * c[x] + c[r] - a[l] - 2 * a[x] - a[r]
            out.append(min(255, abs(gx) + abs(gy)))
    return bytes(out)


def _janela(rows, r, f):
    """f (max ou min) em janela 1D sobre a lista de linhas, por deque ingênuo."""
    n = len(rows)
    return [[f(col) for col in zip(*rows[max(0, i - r):i + r + 1])] for i in range(n)]


def contraste(w, h, r, px):
    rows = [list(px[y * w:y * w + w]) for y in range(h)]

    def dois_eixos(f):
        v = _janela(rows, r, f)
        return [[f(row[max(0, x - r):x + r + 1]) for x in range(w)] for row in v]

    hi, lo = dois_eixos(max), dois_eixos(min)
    return bytes(a - b for p, q in zip(hi, lo) for a, b in zip(p, q))


def distancia(w, h, px):
    inf = 1 << 20
    d = [0 if v == 0 else inf for v in px]
    for y in range(h):
        for x in range(w):
            i = y * w + x
            if x:
                d[i] = min(d[i], d[i - 1] + 1)
            if y:
                d[i] = min(d[i], d[i - w] + 1)
    for y in reversed(range(h)):
        for x in reversed(range(w)):
            i = y * w + x
            if x + 1 < w:
                d[i] = min(d[i], d[i + 1] + 1)
            if y + 1 < h:
                d[i] = min(d[i], d[i + w] + 1)
    return bytes(min(v, 255) for v in d)


def processa(op, r, w, h, body):
    if op == 1:
        return reconstrucao(w, h, body)
    if op == 2:
        return suavizacao(w, h, r, body)
    if op == 3:
        return contorno(w, h, body)
    if op == 4:
        return contraste(w, h, r, body)
    return distancia(w, h, body)
