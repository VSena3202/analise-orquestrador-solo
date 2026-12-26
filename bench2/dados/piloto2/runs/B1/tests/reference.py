"""Referências do programa de quadros (Python 3 puro, sem numpy).

Formato de entrada: quadros concatenados. Cabeçalho de 6 bytes:
  op u8 (1..5); r u8 (0..63 nas ops 2 e 4, 0 nas demais);
  W u16le; H u16le (1..2048).
Corpo: W*H bytes; na op 1, H linhas de (1 byte de filtro + W resíduos).
Saída: W*H bytes por quadro, concatenados, sem cabeçalho.

Cada operação tem duas implementações:
  *_naive: definição direta (lenta, só para imagens pequenas);
  *_fast:  imagem integral, deque (janela deslizante), separável,
           duas passadas (distância L1) e reconstrução por linha.
"""

import math
import random
from collections import deque
from fractions import Fraction

HEADER_LEN = 6
MAX_DIM = 2048
MIB4 = 4 * 1024 * 1024

EXAMPLE_IN = bytes.fromhex("010003000100" "01FF0203" "050004000100" "07000209")
EXAMPLE_OUT = bytes.fromhex("FF0104" "01000102")

KINDS = ("noise", "constant", "gradient", "blocks", "sparse0", "sparse255",
         "extremes", "checker", "natural", "nonzero")


# ---------------------------------------------------------------------------
# Formato
# ---------------------------------------------------------------------------

def check_params(op, r, W, H):
    if op not in (1, 2, 3, 4, 5):
        raise ValueError("op inválida: %r" % (op,))
    if op in (2, 4):
        if not 0 <= r <= 63:
            raise ValueError("r fora de 0..63: %r" % (r,))
    elif r != 0:
        raise ValueError("r deve ser 0 na op %d (recebido %r)" % (op, r))
    if not (1 <= W <= MAX_DIM and 1 <= H <= MAX_DIM):
        raise ValueError("dimensão inválida: %dx%d" % (W, H))


def body_len(op, W, H):
    return H * (W + 1) if op == 1 else W * H


def encode_frame(op, r, W, H, body):
    """Cabeçalho + corpo já pronto (para op 1, body inclui filtros)."""
    check_params(op, r, W, H)
    body = bytes(body)
    if len(body) != body_len(op, W, H):
        raise ValueError("corpo com %d bytes, esperado %d" %
                         (len(body), body_len(op, W, H)))
    return (bytes([op, r]) + W.to_bytes(2, "little") + H.to_bytes(2, "little")
            + body)


def parse_stream(data):
    """Lista de Frame a partir de um fluxo concatenado."""
    frames = []
    pos = 0
    while pos < len(data):
        if pos + HEADER_LEN > len(data):
            raise ValueError("cabeçalho truncado na posição %d" % pos)
        op, r = data[pos], data[pos + 1]
        W = int.from_bytes(data[pos + 2:pos + 4], "little")
        H = int.from_bytes(data[pos + 4:pos + 6], "little")
        check_params(op, r, W, H)
        pos += HEADER_LEN
        n = body_len(op, W, H)
        if pos + n > len(data):
            raise ValueError("corpo truncado (op %d, %dx%d)" % (op, W, H))
        frames.append(Frame(op, r, W, H, data[pos:pos + n]))
        pos += n
    return frames


def encode_stream(frames):
    return b"".join(f.encode() for f in frames)


class Frame:
    """Quadro de entrada com corpo já montado e semente de geração."""

    def __init__(self, op, r, W, H, body, seed=None, kind=""):
        check_params(op, r, W, H)
        body = bytes(body)
        if len(body) != body_len(op, W, H):
            raise ValueError("corpo com %d bytes, esperado %d" %
                             (len(body), body_len(op, W, H)))
        self.op, self.r, self.W, self.H = op, r, W, H
        self.body = body
        self.seed = seed
        self.kind = kind

    @property
    def px(self):
        return self.W * self.H

    def encode(self):
        return encode_frame(self.op, self.r, self.W, self.H, self.body)

    def expected(self, impl="fast"):
        cache = self.__dict__.setdefault("_cache", {})
        if impl not in cache:
            cache[impl] = reference_output(self.op, self.r, self.W, self.H,
                                           self.body, impl)
        return cache[impl]

    def describe(self):
        return "op=%d r=%d W=%d H=%d semente=%s tipo=%s" % (
            self.op, self.r, self.W, self.H, self.seed, self.kind or "-")


# ---------------------------------------------------------------------------
# Op 1: reconstrução de filtros preditivos (estilo PNG)
# ---------------------------------------------------------------------------

def paeth(a, b, c):
    p = a + b - c
    pa = abs(p - a)
    pb = abs(p - b)
    pc = abs(p - c)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c


def predict(f, a, b, c):
    if f == 0:
        return 0
    if f == 1:
        return a
    if f == 2:
        return b
    if f == 3:
        return (a + b) // 2
    if f == 4:
        return paeth(a, b, c)
    raise ValueError("filtro inválido: %r" % (f,))


def op1_decode_naive(W, H, body):
    stride = W + 1
    out = [[0] * W for _ in range(H)]
    for y in range(H):
        f = body[y * stride]
        for x in range(W):
            res = body[y * stride + 1 + x]
            a = out[y][x - 1] if x > 0 else 0
            b = out[y - 1][x] if y > 0 else 0
            c = out[y - 1][x - 1] if (x > 0 and y > 0) else 0
            out[y][x] = (res + predict(f, a, b, c)) & 255
    return bytes(v for row in out for v in row)


def op1_decode_fast(W, H, body):
    stride = W + 1
    out = bytearray()
    prev = [0] * (W + 1)  # prev[x + 1] = pixel de cima em x; prev[0] = 0
    pos = 0
    for _ in range(H):
        f = body[pos]
        res = body[pos + 1:pos + stride]
        pos += stride
        cur = [0] * (W + 1)
        if f == 0:
            cur[1:] = res
        elif f == 1:
            a = 0
            for x in range(W):
                a = (res[x] + a) & 255
                cur[x + 1] = a
        elif f == 2:
            cur[1:] = [(rv + pv) & 255 for rv, pv in zip(res, prev[1:])]
        elif f == 3:
            a = 0
            for x in range(W):
                a = (res[x] + ((a + prev[x + 1]) >> 1)) & 255
                cur[x + 1] = a
        elif f == 4:
            a = 0
            c = 0
            for x in range(W):
                b = prev[x + 1]
                pp = a + b - c
                pa = abs(pp - a)
                pb = abs(pp - b)
                pc = abs(pp - c)
                if pa <= pb and pa <= pc:
                    pred = a
                elif pb <= pc:
                    pred = b
                else:
                    pred = c
                a = (res[x] + pred) & 255
                cur[x + 1] = a
                c = b
        else:
            raise ValueError("filtro inválido: %r" % (f,))
        out += bytes(cur[1:])
        prev = cur
    return bytes(out)


def op1_body_from_image(W, H, img, filters):
    """Codifica uma imagem (W*H bytes) com um filtro por linha."""
    if len(filters) != H:
        raise ValueError("são necessários %d filtros" % H)
    out = bytearray()
    for y in range(H):
        f = filters[y]
        out.append(f)
        for x in range(W):
            a = img[y * W + x - 1] if x > 0 else 0
            b = img[(y - 1) * W + x] if y > 0 else 0
            c = img[(y - 1) * W + x - 1] if (x > 0 and y > 0) else 0
            out.append((img[y * W + x] - predict(f, a, b, c)) & 255)
    return bytes(out)


def op1_body_random(rng, W, H):
    """Filtros e resíduos aleatórios (não correspondem a imagem alguma)."""
    out = bytearray()
    for _ in range(H):
        out.append(rng.randrange(5))
        out += rng.randbytes(W)
    return bytes(out)


# ---------------------------------------------------------------------------
# Janela (ops 2 e 4)
# ---------------------------------------------------------------------------

def _window(x, y, W, H, r):
    return max(0, y - r), min(H, y + r + 1), max(0, x - r), min(W, x + r + 1)


def op2_naive(W, H, r, img):
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            y0, y1, x0, x1 = _window(x, y, W, H, r)
            S = 0
            n = 0
            for yy in range(y0, y1):
                base = yy * W
                for xx in range(x0, x1):
                    S += img[base + xx]
                    n += 1
            out[y * W + x] = (2 * S + n) // (2 * n)
    return bytes(out)


def _box_sums(W, H, r, img):
    """Gera (S, n) por pixel usando imagem integral."""
    stride = W + 1
    I = [0] * (stride * (H + 1))
    for y in range(H):
        rowsum = 0
        base = (y + 1) * stride
        pbase = y * stride
        for x in range(W):
            rowsum += img[y * W + x]
            I[base + x + 1] = I[pbase + x + 1] + rowsum
    for y in range(H):
        y0, y1, _, _ = _window(0, y, W, H, r)
        for x in range(W):
            _, _, x0, x1 = _window(x, y, W, H, r)
            S = (I[y1 * stride + x1] - I[y0 * stride + x1]
                 - I[y1 * stride + x0] + I[y0 * stride + x0])
            yield S, (y1 - y0) * (x1 - x0)


def op2_fast(W, H, r, img):
    stride = W + 1
    I = [0] * (stride * (H + 1))
    for y in range(H):
        rowsum = 0
        base = (y + 1) * stride
        pbase = y * stride
        for x in range(W):
            rowsum += img[y * W + x]
            I[base + x + 1] = I[pbase + x + 1] + rowsum
    cols = [(max(0, x - r), min(W, x + r + 1)) for x in range(W)]
    out = bytearray(W * H)
    for y in range(H):
        y0 = max(0, y - r)
        y1 = min(H, y + r + 1)
        hh = y1 - y0
        top = I[y1 * stride:(y1 + 1) * stride]
        bot = I[y0 * stride:(y0 + 1) * stride]
        base = y * W
        for x, (x0, x1) in enumerate(cols):
            S = top[x1] - bot[x1] - top[x0] + bot[x0]
            n = hh * (x1 - x0)
            out[base + x] = (2 * S + n) // (2 * n)
    return bytes(out)


def count_mean_ties(W, H, r, img):
    """Pixels cuja média cai exatamente em k + 0.5 (empate do arredondamento)."""
    return sum(1 for S, n in _box_sums(W, H, r, img) if (2 * S) % (2 * n) == n)


def sliding_max(a, r):
    """out[i] = max(a[max(0,i-r) .. min(n-1,i+r)]) com deque monotônica."""
    n = len(a)
    out = [0] * n
    dq = deque()
    j = 0
    for i in range(n):
        hi = min(n - 1, i + r)
        while j <= hi:
            v = a[j]
            while dq and a[dq[-1]] <= v:
                dq.pop()
            dq.append(j)
            j += 1
        lo = i - r
        while dq[0] < lo:
            dq.popleft()
        out[i] = a[dq[0]]
    return out


def op4_naive(W, H, r, img):
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            y0, y1, x0, x1 = _window(x, y, W, H, r)
            vals = [img[yy * W + xx] for yy in range(y0, y1) for xx in range(x0, x1)]
            out[y * W + x] = max(vals) - min(vals)
    return bytes(out)


def op4_fast(W, H, r, img):
    # max e min são separáveis: primeiro por linha, depois por coluna.
    rmax = []
    rmin = []
    for y in range(H):
        row = list(img[y * W:(y + 1) * W])
        rmax.append(sliding_max(row, r))
        rmin.append([-v for v in sliding_max([-v for v in row], r)])
    out = bytearray(W * H)
    for x in range(W):
        cmax = sliding_max([rmax[y][x] for y in range(H)], r)
        cmin = [-v for v in sliding_max([-rmin[y][x] for y in range(H)], r)]
        for y in range(H):
            out[y * W + x] = cmax[y] - cmin[y]
    return bytes(out)


# ---------------------------------------------------------------------------
# Op 3: Sobel com replicação de borda
# ---------------------------------------------------------------------------

KX = ((-1, 0, 1), (-2, 0, 2), (-1, 0, 1))
KY = ((-1, -2, -1), (0, 0, 0), (1, 2, 1))


def _clamp(v, lo, hi):
    return lo if v < lo else (hi if v > hi else v)


def op3_naive(W, H, img):
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            gx = 0
            gy = 0
            for dy in (-1, 0, 1):
                yy = _clamp(y + dy, 0, H - 1)
                for dx in (-1, 0, 1):
                    xx = _clamp(x + dx, 0, W - 1)
                    v = img[yy * W + xx]
                    gx += KX[dy + 1][dx + 1] * v
                    gy += KY[dy + 1][dx + 1] * v
            out[y * W + x] = min(255, abs(gx) + abs(gy))
    return bytes(out)


def op3_fast(W, H, img):
    out = bytearray(W * H)
    rows = [img[y * W:(y + 1) * W] for y in range(H)]
    xl = [max(x - 1, 0) for x in range(W)]
    xr = [min(x + 1, W - 1) for x in range(W)]
    for y in range(H):
        up = rows[max(y - 1, 0)]
        mid = rows[y]
        dn = rows[min(y + 1, H - 1)]
        vs = [u + 2 * m + d for u, m, d in zip(up, mid, dn)]   # suavização vertical
        vd = [d - u for u, d in zip(up, dn)]                    # derivada vertical
        base = y * W
        for x in range(W):
            gx = vs[xr[x]] - vs[xl[x]]
            gy = vd[xl[x]] + 2 * vd[x] + vd[xr[x]]
            v = abs(gx) + abs(gy)
            out[base + x] = v if v < 255 else 255
    return bytes(out)


# ---------------------------------------------------------------------------
# Op 5: distância Manhattan ao zero mais próximo, saturada em 255
# ---------------------------------------------------------------------------

def op5_naive(W, H, img):
    zeros = [(y, x) for y in range(H) for x in range(W) if img[y * W + x] == 0]
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            d = min((abs(y - zy) + abs(x - zx) for zy, zx in zeros), default=255)
            out[y * W + x] = min(255, d)
    return bytes(out)


def op5_fast(W, H, img):
    """Duas passadas (cima/esquerda, depois baixo/direita): exata para L1."""
    INF = 1 << 30
    d = [0 if v == 0 else INF for v in img]
    for y in range(H):
        base = y * W
        for x in range(W):
            i = base + x
            v = d[i]
            if y > 0 and d[i - W] + 1 < v:
                v = d[i - W] + 1
            if x > 0 and d[i - 1] + 1 < v:
                v = d[i - 1] + 1
            d[i] = v
    for y in range(H - 1, -1, -1):
        base = y * W
        for x in range(W - 1, -1, -1):
            i = base + x
            v = d[i]
            if y < H - 1 and d[i + W] + 1 < v:
                v = d[i + W] + 1
            if x < W - 1 and d[i + 1] + 1 < v:
                v = d[i + 1] + 1
            d[i] = v
    return bytes(255 if v > 255 else v for v in d)


# ---------------------------------------------------------------------------
# Despacho
# ---------------------------------------------------------------------------

def reference_output(op, r, W, H, body, impl="fast"):
    if impl not in ("fast", "naive"):
        raise ValueError("impl inválida: %r" % (impl,))
    fast = impl == "fast"
    check_params(op, r, W, H)
    if len(body) != body_len(op, W, H):
        raise ValueError("corpo com tamanho errado")
    if op == 1:
        return op1_decode_fast(W, H, body) if fast else op1_decode_naive(W, H, body)
    if op == 2:
        return op2_fast(W, H, r, body) if fast else op2_naive(W, H, r, body)
    if op == 3:
        return op3_fast(W, H, body) if fast else op3_naive(W, H, body)
    if op == 4:
        return op4_fast(W, H, r, body) if fast else op4_naive(W, H, r, body)
    return op5_fast(W, H, body) if fast else op5_naive(W, H, body)


def _cost(op, r, W, H, img):
    px = W * H
    if op == 1:
        return 5 * px
    if op in (2, 4):
        return px * min(W, 2 * r + 1) * min(H, 2 * r + 1)
    if op == 3:
        return 9 * px
    return px * (img.count(0) + 1)


def cross_check(frame, budget=20000):
    """Compara naive x rápida quando o custo da naive cabe no orçamento.

    Retorna True (comparado e igual), None (custo alto demais, não comparado)
    ou lança AssertionError se divergirem.
    """
    if _cost(frame.op, frame.r, frame.W, frame.H, frame.body) > budget:
        return None
    a = frame.expected("naive")
    b = frame.expected("fast")
    if a != b:
        i = next(k for k in range(len(a)) if a[k] != b[k])
        raise AssertionError("naive != rápida em %s, pos=(x=%d,y=%d)" %
                             (frame.describe(), i % frame.W, i // frame.W))
    return True


# ---------------------------------------------------------------------------
# Geradores de imagem (bytes, W*H, linha a linha)
# ---------------------------------------------------------------------------

def img_noise(rng, W, H):
    return rng.randbytes(W * H)


def img_constant(rng, W, H):
    return bytes([rng.randrange(256)]) * (W * H)


def img_gradient(rng, W, H):
    fx = rng.random() < 0.5
    fy = rng.random() < 0.5
    out = bytearray(W * H)
    for y in range(H):
        vy = (y * 255) // max(H - 1, 1)
        if fy:
            vy = 255 - vy
        for x in range(W):
            vx = (x * 255) // max(W - 1, 1)
            if fx:
                vx = 255 - vx
            out[y * W + x] = (vx + vy) // 2
    return bytes(out)


def img_blocks(rng, W, H):
    bs = rng.choice((1, 2, 3, 4, 8, 16, 33))
    bw = (W + bs - 1) // bs
    bh = (H + bs - 1) // bs
    vals = [rng.randrange(256) for _ in range(bw * bh)]
    out = bytearray(W * H)
    for y in range(H):
        by = (y // bs) * bw
        for x in range(W):
            out[y * W + x] = vals[by + x // bs]
    return bytes(out)


def img_sparse(rng, W, H, bg, density):
    n = W * H
    out = bytearray([bg]) * n
    k = min(n, max(1, int(n * density)))
    for i in rng.sample(range(n), k):
        out[i] = rng.randrange(256)
    return bytes(out)


def img_extremes(rng, W, H):
    return bytes(255 if b & 1 else 0 for b in rng.randbytes(W * H))


def img_checker(rng, W, H):
    s = rng.choice((1, 2, 3, 5, 8, 17))
    lo, hi = rng.choice(((0, 255), (255, 0), (20, 230)))
    out = bytearray(W * H)
    for y in range(H):
        for x in range(W):
            out[y * W + x] = hi if ((x // s) + (y // s)) & 1 else lo
    return bytes(out)


def img_nonzero(rng, W, H):
    return bytes(1 + (b % 255) for b in rng.randbytes(W * H))


def img_natural(rng, W, H):
    """Imagem suave (senos de baixa frequência) com ruído pequeno."""
    p1 = rng.uniform(0, 6.283)
    p2 = rng.uniform(0, 6.283)
    fx = rng.uniform(0.005, 0.1)
    fy = rng.uniform(0.005, 0.1)
    amp = rng.uniform(20, 90)
    noise = rng.randint(0, 8)
    sx = [math.sin(x * fx + p1) for x in range(W)]
    cy = [amp * math.cos(y * fy + p2) for y in range(H)]
    s2 = [25 * math.sin(i * 0.003 + p1) for i in range(W + H)]
    nz = rng.randbytes(W * H)
    m = 2 * noise + 1
    out = bytearray(W * H)
    for y in range(H):
        cyy = cy[y]
        base = y * W
        for x in range(W):
            v = int(128 + sx[x] * cyy + s2[x + y] + (nz[base + x] % m) - noise)
            out[base + x] = 0 if v < 0 else (255 if v > 255 else v)
    return bytes(out)


IMAGE_MAKERS = {
    "noise": img_noise,
    "constant": img_constant,
    "gradient": img_gradient,
    "blocks": img_blocks,
    "sparse0": lambda rng, W, H: img_sparse(rng, W, H, 0, 0.05),
    "sparse255": lambda rng, W, H: img_sparse(rng, W, H, 255, 0.01),
    "extremes": img_extremes,
    "checker": img_checker,
    "natural": img_natural,
    "nonzero": img_nonzero,
}


def make_image(kind, rng, W, H):
    return IMAGE_MAKERS[kind](rng, W, H)


def op1_filters(rng, H, filt):
    """filt: 'mixed' (aleatório por linha), inteiro 0..4 ou lista de H filtros."""
    if filt == "mixed":
        return [rng.randrange(5) for _ in range(H)]
    if isinstance(filt, int):
        return [filt] * H
    return list(filt)


def make_frame(op, W, H, rng, kind="natural", r=0, filt="mixed", raw=False,
               seed=None, img=None):
    """Monta um Frame de entrada.

    img: imagem explícita (W*H bytes); se None, gera por 'kind' com rng.
    Na op 1 o corpo é codificado a partir da imagem (com filtros de 'filt');
    raw=True gera filtros e resíduos aleatórios sem imagem de origem.
    """
    if op == 1 and raw:
        return Frame(1, 0, W, H, op1_body_random(rng, W, H), seed,
                     "resíduos-aleatórios")
    if img is None:
        img = make_image(kind, rng, W, H)
    if op == 1:
        filters = op1_filters(rng, H, filt)
        body = op1_body_from_image(W, H, img, filters)
        label = "%s/filtros=%s" % (kind, filt if isinstance(filt, (str, int)) else "lista")
        return Frame(1, 0, W, H, body, seed, label)
    return Frame(op, r, W, H, img, seed, kind)


# ---------------------------------------------------------------------------
# Autoverificação
# ---------------------------------------------------------------------------

def self_check(seed=7, cases=400):
    """Confere: exemplo literal, naive x rápida em casos aleatórios,
    ida e volta da op 1, Paeth sobre valores extremos e empates da média.
    Lança AssertionError em caso de divergência. Retorna nº de verificações."""
    n = 0

    frames = parse_stream(EXAMPLE_IN)
    for impl in ("naive", "fast"):
        got = b"".join(f.expected(impl) for f in frames)
        assert got == EXAMPLE_OUT, "exemplo do enunciado divergiu (%s)" % impl
    n += 2

    rng = random.Random(seed)
    for _ in range(cases):
        op = rng.randint(1, 5)
        W = rng.randint(1, 12)
        H = rng.randint(1, 12)
        r = rng.randint(0, 63) if op in (2, 4) else 0
        kind = rng.choice(KINDS)
        fr = make_frame(op, W, H, rng, kind=kind, r=r, filt="mixed",
                        raw=(op == 1 and rng.random() < 0.3))
        assert fr.expected("naive") == fr.expected("fast"), fr.describe()
        n += 1

    # ida e volta da op 1: decodificar a codificação recupera a imagem
    for _ in range(60):
        W = rng.randint(1, 20)
        H = rng.randint(1, 20)
        img = make_image(rng.choice(KINDS), rng, W, H)
        filters = op1_filters(rng, H, "mixed")
        body = op1_body_from_image(W, H, img, filters)
        assert op1_decode_naive(W, H, body) == img, "op1 naive: ida e volta"
        assert op1_decode_fast(W, H, body) == img, "op1 rápida: ida e volta"
        n += 1

    # Paeth exaustivo sobre valores extremos (2x2, pixel (1,1) com filtro 4)
    E = (0, 1, 2, 127, 128, 129, 253, 254, 255)
    for A in E:
        for B in E:
            for C in E:
                P = paeth(A, B, C)
                img = bytes([C, B, A, P])
                body = op1_body_from_image(2, 2, img, [0, 4])
                out_n = op1_decode_naive(2, 2, body)
                out_f = op1_decode_fast(2, 2, body)
                assert out_n == img and out_f == img, ("Paeth", A, B, C)
                n += 1

    # empates de arredondamento: S/n = k + 0.5 -> k + 1
    for nn in range(2, 131, 2):
        for k in range(0, 256):
            S = k * nn + nn // 2
            assert Fraction(S, nn) - k == Fraction(1, 2)
            assert (2 * S + nn) // (2 * nn) == k + 1
            n += 1
    return n


if __name__ == "__main__":
    import sys
    total = self_check()
    sys.stdout.write("autoverificação da referência OK (%d verificações)\n" % total)
