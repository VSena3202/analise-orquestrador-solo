"""Gerador determinístico de quadros sintéticos."""
import random
from reference import frame


def pixels(rng, n, w, kind):
    if kind == "noise":
        return rng.randbytes(n)
    if kind == "binary":
        return bytes(rng.choices((0, 255), k=n))
    if kind == "white":
        return b"\xff" * n
    if kind == "black":
        return bytes(n)
    if kind == "low":
        return bytes(rng.choices(range(4), k=n))
    if kind == "sparse":                      # raríssimas fontes
        b = bytearray(b"\x07" * n)
        for _ in range(max(1, n // 20000)):
            b[rng.randrange(n)] = 0
        return bytes(b)
    if kind == "smooth":
        a, c = rng.randrange(1, 5), rng.randrange(1, 5)
        noise = rng.randbytes(n)
        return bytes((((i % w) * a + (i // w) * c) // 4 + (noise[i] & 7)) & 255
                     for i in range(n))
    raise ValueError(kind)


KINDS = ("noise", "binary", "white", "black", "low", "sparse", "smooth")


def make(rng, op, r, w, h, kind=None, filters=(0, 1, 2, 3, 4)):
    kind = kind or rng.choice(KINDS)
    if op == 1:
        body = bytearray()
        px = pixels(rng, w * h, w, kind)
        for y in range(h):
            body.append(rng.choice(filters))
            body += px[y * w:(y + 1) * w]
        return frame(1, 0, w, h, body)
    return frame(op, r if op in (2, 4) else 0, w, h, pixels(rng, w * h, w, kind))
