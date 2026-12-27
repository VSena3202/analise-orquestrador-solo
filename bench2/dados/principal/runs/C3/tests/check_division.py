#!/usr/bin/env python3
"""Prova exaustiva das divisões por multiplicação de blur.nim.

Para todo n = linhas*colunas possível, verifica nas duas margens de cada
quociente que ((u+rd)*m >> 16) >> s == u // n para 0 <= u + rd <= 65535. Aceita
também o m vizinho quando a fração fica tão perto de 1/2 que a divisão em
float32 da versão vetorial poderia arredondar para o outro lado.
"""
products = {a * b for a in range(1, 128) for b in range(1, 128)}
for n in sorted(products - {1, 2}):
    s = (n - 1).bit_length() - 1
    top = 1 << (16 + s)
    frac = top % n / n
    options = {(2 * top + n) // (2 * n)}
    if abs(frac - 0.5) < 0.01:
        options = {top // n, top // n + 1}
    for m in options:
        assert m < 65536, n
        rd = int(m * n < top)
        for k in range(65535 // n + 2):
            for u in (k * n - 1, k * n, 65535 - rd):
                if 0 <= u and u + rd <= 65535:
                    assert ((u + rd) * m >> 16) >> s == u // n, (n, m, u)
for u in range(512):  # n = 2 usa constantes próprias (rd = 1, m = 65535, sh = 32768)
    assert ((u + 1) * 65535 >> 16) * 32768 >> 16 == u // 2
print(f"{len(products)} divisores ok")
