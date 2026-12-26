"""Gerador deterministico de quadros para os testes do programa camera.

Cada quadro e descrito por (op, r, W, H, kind, seed, filt) e produzido por
make_frame(). Mesmos argumentos geram sempre os mesmos bytes.
"""
import random
import struct
import zlib
from array import array

HDR = struct.Struct('<BBHH')

# Conteudos de imagem (ops 2..5) e de residuos (op 1).
IMAGE_KINDS = (
    'noise', 'const0', 'const255', 'constv', 'grad', 'blocks', 'checker',
    'sp50', 'sp01', 'sp0001', 'onezero', 'nozero', 'stripesv', 'stripesh',
    'ties', 'small01', 'small',
)


def seed_for(*parts):
    """Semente estavel derivada de partes textuais."""
    return zlib.crc32(repr(parts).encode()) & 0x7FFFFFFF


def _sparse(rng, n, p):
    """Pixels zero com probabilidade ~p; demais em 1..255."""
    thr = int(p * 65536)
    mask = array('H')
    mask.frombytes(rng.randbytes(2 * n))
    vals = rng.randbytes(n)
    return bytes([0 if t < thr else 1 + v % 255 for t, v in zip(mask, vals)])


def _rows_from(fn, W, H):
    return b''.join(fn(y) for y in range(H))


def pixels(kind, W, H, rng):
    """Gera W*H bytes (linha por linha) do conteudo indicado."""
    n = W * H
    if kind == 'noise':
        return rng.randbytes(n)
    if kind == 'const0':
        return bytes(n)
    if kind == 'const255':
        return b'\xff' * n
    if kind == 'constv':
        return bytes([rng.randint(1, 254)]) * n
    if kind == 'grad':
        mode = rng.randrange(3)
        if mode == 0:
            row = bytes(x * 255 // max(W - 1, 1) for x in range(W))
            return row * H
        if mode == 1:
            return _rows_from(lambda y: bytes([y * 255 // max(H - 1, 1)]) * W, W, H)
        return _rows_from(
            lambda y: bytes((x + y) * 255 // max(W + H - 2, 1) for x in range(W)), W, H)
    if kind == 'blocks':
        bs = rng.choice((1, 2, 3, 4, 7, 8, 16, 33))
        bw = -(-W // bs)
        bh = -(-H // bs)
        vals = rng.randbytes(bw * bh)

        def brow(y):
            base = (y // bs) * bw
            rv = vals[base:base + bw]
            return bytes([rv[x // bs] for x in range(W)])
        return _rows_from(brow, W, H)
    if kind == 'checker':
        s = rng.choice((1, 2, 3, 8))
        even = bytes([255 if (x // s) & 1 else 0 for x in range(W)])
        odd = bytes([255 - v for v in even])
        return _rows_from(lambda y: even if (y // s) % 2 == 0 else odd, W, H)
    if kind == 'sp50':
        return _sparse(rng, n, 0.5)
    if kind == 'sp01':
        return _sparse(rng, n, 0.01)
    if kind == 'sp0001':
        return _sparse(rng, n, 0.0001)
    if kind == 'nozero':
        return _sparse(rng, n, 0.0)
    if kind == 'onezero':
        buf = bytearray(_sparse(rng, n, 0.0))
        buf[rng.randrange(n)] = 0
        return bytes(buf)
    if kind.startswith('zeroat:'):
        xs, ys = kind.split(':', 1)[1].split(',')
        x = min(max(int(xs), 0), W - 1)
        y = min(max(int(ys), 0), H - 1)
        buf = bytearray(_sparse(rng, n, 0.0))
        buf[y * W + x] = 0
        return bytes(buf)
    if kind == 'stripesv':
        p = rng.randint(1, 9)
        cols = rng.randbytes(W // p + 2)
        row = bytes([cols[x // p] for x in range(W)])
        return row * H
    if kind == 'stripesh':
        p = rng.randint(1, 9)
        rv = rng.randbytes(H // p + 2)
        return _rows_from(lambda y: bytes([rv[y // p]]) * W, W, H)
    if kind == 'ties':
        return bytes([rng.choice((0, 1, 2, 3)) for _ in range(n)])
    if kind == 'small01':
        return bytes([rng.randrange(2) for _ in range(n)])
    if kind == 'small':
        return bytes([rng.randint(-3, 3) & 255 for _ in range(n)])
    raise ValueError(f'conteudo desconhecido: {kind}')


def make_frame(op, r, W, H, kind, seed, filt=None):
    """Monta um quadro completo (cabecalho + corpo).

    filt: None para filtros aleatorios por linha (op 1), ou 0..4 fixo."""
    rng = random.Random(seed)
    if op not in (2, 4):
        r = 0
    if op == 1:
        res = pixels(kind, W, H, rng)
        body = bytearray()
        for y in range(H):
            body.append(rng.randrange(5) if filt is None else filt)
            body += res[y * W:(y + 1) * W]
        return HDR.pack(op, r, W, H) + bytes(body)
    return HDR.pack(op, r, W, H) + pixels(kind, W, H, rng)


def make_spec(op, W, H, kind, seed, r=0, filt=None):
    """Dicionario de um quadro, com r zerado nas ops que nao o usam."""
    return dict(op=op, r=r if op in (2, 4) else 0, W=W, H=H,
                kind=kind, seed=seed, filt=filt)


def spec_bytes(s):
    return make_frame(s['op'], s['r'], s['W'], s['H'], s['kind'], s['seed'], s['filt'])


def spec_label(s):
    text = (f"op={s['op']} r={s['r']} W={s['W']} H={s['H']} semente={s['seed']} "
            f"conteudo={s['kind']}")
    if s['op'] == 1:
        text += f" filtro={'aleatorio' if s['filt'] is None else s['filt']}"
    return text


if __name__ == '__main__':
    import hashlib
    h = hashlib.sha256()
    for op in range(1, 6):
        for kind in IMAGE_KINDS:
            h.update(make_frame(op, 2 if op in (2, 4) else 0, 13, 7, kind, 99))
    print('gen ok, digest', h.hexdigest()[:16])
