#!/usr/bin/env python3
"""Verifica exaustivamente a aritmética inteira usada na operação 2 (src/blur.nim)."""


def exponent(n):
    return max(n - 1, 1).bit_length() - 1


def small():
    """r <= 7: recíproco exato para toda soma possível."""
    for n in sorted({w * h for w in range(2, 16) for h in range(2, 16)}):
        k = exponent(n)
        extra = int(n == 196)
        inv, post = ((1 << (16 + k)) + (0 if extra else n - 1)) // n, 1 << (16 - k)
        assert inv < 65536 and post < 65536
        # floor(S/n) só pode falhar logo antes ou logo depois de um múltiplo de n
        for q in range(256):
            for s in (q * n, q * n + n - 1):
                if s <= 255 * n + n // 2:
                    s += extra
                    assert ((s * inv >> 16) * post) >> 16 == q == ((s * inv) >> 16) >> k, (n, s)


def estimate_ok(top, n, f):
    """f(V) deve valer floor(V/n) ou uma unidade a menos; o erro é máximo antes de cada salto."""
    for q in range(1, top // n + 2):
        for v in (q * n - 1, q * n):
            if 0 <= v <= top:
                e = v // n - f(v)
                assert 0 <= e <= 1, (n, v, e)


def large():
    """r >= 8: estimativa de dq com erro 0 ou -1 e intervalos que cabem em 16 bits."""
    for h in range(2, 128):
        k = (255 + h) // h
        for w in range(2, 128):
            n = w * h
            assert k * n >= 256 * w
            top = k * n + (h + 1) * w + 255 * w + w       # V = K*n + R + D + ajuste
            inv2 = 131072 // n
            assert inv2 < 65536 and 32385 + 16129 < 65536 and k * n + w < 65536
            estimate_ok(top, n, lambda v: (v >> 1) * inv2 >> 16)
            eb = exponent(h)
            for ea in {0, exponent(w), exponent(max(2, w // 2 + 1))}:
                if ea + eb >= 1 and ea <= exponent(w):
                    inv = ((65536 << ea) // w * ((65536 << eb) // h) >> 16) >> (ea + eb - 1)
                    estimate_ok(top, n, lambda v: (v >> 1) * inv >> 16)
    for r in range(8, 47):                                 # regime permanente direto
        h = 2 * r + 1
        k = (255 + h) // h
        for w in range(2, h + 1):
            n = w * h
            top = k * n + n + 255 * w
            assert top < 65536, (r, top)
            inv = 65536 // n
            estimate_ok(top, n, lambda v: v * inv >> 16)


small()
large()
print("ok")
