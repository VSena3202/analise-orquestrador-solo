"""Gerador deterministico de entradas do processador de quadros binarios.

Quadro (little-endian): op u8, r u8, W u16, H u16, corpo.
Corpo: W*H bytes (ops 2..5); na op 1, H linhas de (1 byte de filtro + W residuos).
Sem laco por pixel em imagens grandes: usa bytes, translate, fatias e uma
soma mod 256 em lote (SWAR com inteiros grandes).
"""
import math
import random
import struct
from collections import namedtuple

OPS = (1, 2, 3, 4, 5)
MAX_QUADROS = 64
MAX_PIXELS = 8388608
MAX_DIM = 2048
EXEMPLO_ENTRADA = bytes.fromhex("010003000100 01FF0203 050004000100 07000209")
EXEMPLO_SAIDA = bytes.fromhex("FF0104 01000102")

# nome: nome do lote; entrada: bytes para stdin; ops: operacoes presentes
Caso = namedtuple("Caso", "nome entrada ops")
Quadro = namedtuple("Quadro", "op r w h corpo")

CONTEUDOS = ("aleat", "zero", "cheio", "nao_zero", "blocos", "meias",
             "gradiente", "suave_ruido")
FILTROS = ("aleat", "fixo0", "fixo1", "fixo2", "fixo3", "fixo4",
           "ciclico", "longo", "quatro_dois")

_TAB_SOMA = [bytes((i + c) & 255 for i in range(256)) for c in range(256)]
_MASC15 = bytes(i & 15 for i in range(256))
_NAO_ZERO = bytes(i if i else 1 for i in range(256))


# ---------------------------------------------------------------- formato

def tamanho_corpo(op, w, h):
    return h * (w + 1) if op == 1 else w * h


def novo(op, r, w, h, corpo):
    """Valida um quadro e devolve Quadro (r so vale nas ops 2 e 4)."""
    if op not in OPS:
        raise ValueError("op invalida: %r" % (op,))
    if not (1 <= w <= MAX_DIM and 1 <= h <= MAX_DIM):
        raise ValueError("dimensao invalida: %dx%d" % (w, h))
    if op in (2, 4):
        if not 0 <= r <= 63:
            raise ValueError("raio invalido: %d" % r)
    elif r != 0:
        raise ValueError("r deve ser 0 na op %d" % op)
    if len(corpo) != tamanho_corpo(op, w, h):
        raise ValueError("corpo com %d bytes, esperado %d"
                         % (len(corpo), tamanho_corpo(op, w, h)))
    return Quadro(op, r, w, h, bytes(corpo))


def quadro_bytes(q):
    return bytes((q.op, q.r)) + struct.pack("<HH", q.w, q.h) + q.corpo


def codificar(quadros):
    return b"".join(quadro_bytes(q) for q in quadros)


def dividir(entrada):
    """Interpreta uma entrada completa em lista de Quadro (valida tudo)."""
    quadros = []
    pos = 0
    while pos < len(entrada):
        if len(entrada) - pos < 6:
            raise ValueError("cabecalho truncado em %d" % pos)
        op, r = entrada[pos], entrada[pos + 1]
        w, h = struct.unpack_from("<HH", entrada, pos + 2)
        pos += 6
        t = tamanho_corpo(op, w, h)
        if pos + t > len(entrada):
            raise ValueError("corpo truncado em %d" % pos)
        quadros.append(novo(op, r, w, h, entrada[pos:pos + t]))
        pos += t
    return quadros


def empacotar(quadros, nome):
    """Divide quadros em lotes respeitando 64 quadros e 8.388.608 pixels."""
    lotes = []
    atual = []
    px = 0
    for q in quadros:
        p = q.w * q.h
        if atual and (len(atual) == MAX_QUADROS or px + p > MAX_PIXELS):
            lotes.append(atual)
            atual = []
            px = 0
        atual.append(q)
        px += p
    if atual:
        lotes.append(atual)
    casos = []
    for i, lote in enumerate(lotes):
        sufixo = "" if len(lotes) == 1 else "#%d" % (i + 1)
        casos.append(Caso(nome + sufixo, codificar(lote),
                          frozenset(q.op for q in lote)))
    return casos


# ---------------------------------------------------------------- conteudo

def gradiente(w, h, a, b):
    """Pixel (x, y) = (a*x + b*y) mod 256, feito por translate por linha."""
    rampa = bytes((a * x) & 255 for x in range(w))
    return b"".join(rampa.translate(_TAB_SOMA[(b * y) & 255]) for y in range(h))


def somar_mod256(a, b):
    """Soma byte a byte mod 256 de dois bytes de mesmo tamanho, sem laco.

    Lanes de 7 bits somam sem vazar (max 254); o bit 7 e corrigido com XOR.
    """
    n = len(a)
    if n == 0:
        return b""
    x = int.from_bytes(a, "little")
    y = int.from_bytes(b, "little")
    m7 = int.from_bytes(b"\x7f" * n, "little")
    m8 = int.from_bytes(b"\x80" * n, "little")
    return (((x & m7) + (y & m7)) ^ ((x ^ y) & m8)).to_bytes(n, "little")


def blocos01(w, h, rng):
    """Blocos grandes de 0 ou 255 (tamanho do bloco ~ fracao da imagem)."""
    bw = rng.randint(max(1, w // 6), max(1, w // 2))
    bh = rng.randint(max(1, h // 6), max(1, h // 2))
    nbx = -(-w // bw)
    nby = -(-h // bh)
    vals = [rng.choice((0, 255)) for _ in range(nbx * nby)]
    linhas = []
    for by in range(nby):
        faixa = b"".join(bytes((vals[by * nbx + bx],)) * min(bw, w - bx * bw)
                         for bx in range(nbx))
        linhas.extend([faixa] * min(bh, h - by * bh))
    return b"".join(linhas)


def meias(w, h):
    """Faixas de 127 linhas de 255 seguidas de 127 linhas de 0 (adversarial)."""
    return b"".join((b"\xff" if (y // 127) % 2 == 0 else b"\x00") * w
                    for y in range(h))


def conteudo(tipo, w, h, rng):
    n = w * h
    if tipo == "aleat":
        return rng.randbytes(n)
    if tipo == "zero":
        return bytes(n)
    if tipo == "cheio":
        return b"\xff" * n
    if tipo == "nao_zero":
        return rng.randbytes(n).translate(_NAO_ZERO)
    if tipo == "blocos":
        return blocos01(w, h, rng)
    if tipo == "meias":
        return meias(w, h)
    if tipo == "gradiente":
        return gradiente(w, h, rng.randrange(256), rng.randrange(256))
    if tipo == "suave_ruido":
        base = gradiente(w, h, rng.randint(0, 2), rng.randint(0, 2))
        return somar_mod256(base, rng.randbytes(n).translate(_MASC15))
    raise ValueError("tipo de conteudo desconhecido: " + tipo)


def imagem_com_zeros(w, h, posicoes, rng):
    """Imagem sem zeros exceto nas posicoes dadas (indices y*W+x)."""
    ba = bytearray(rng.randbytes(w * h).translate(_NAO_ZERO))
    for p in posicoes:
        ba[p] = 0
    return bytes(ba)


def esparsos(w, h, k, rng):
    return imagem_com_zeros(w, h, rng.sample(range(w * h), k), rng)


def posicoes_marcantes(w, h):
    return sorted({0, w - 1, (h - 1) * w, h * w - 1, (h // 2) * w + w // 2})


# ---------------------------------------------------------------- op 1

def filtros_para(tipo, h, rng):
    if tipo == "aleat":
        return [rng.randrange(5) for _ in range(h)]
    if tipo.startswith("fixo"):
        return [int(tipo[4:])] * h
    if tipo == "ciclico":
        return [y % 5 for y in range(h)]
    if tipo == "longo":
        out = []
        while len(out) < h:
            out += [rng.randrange(5)] * rng.randint(50, 400)
        return out[:h]
    if tipo == "quatro_dois":
        out = []
        while len(out) < h:
            out += [4] + [2] * rng.randint(1, 200)
        return out[:h]
    raise ValueError("tipo de filtro desconhecido: " + tipo)


def corpo_png(w, h, filtros, residuos):
    partes = []
    for y in range(h):
        partes.append(bytes((filtros[y],)))
        partes.append(residuos[y * w:(y + 1) * w])
    return b"".join(partes)


def quadro_img(op, w, h, tipo, rng, r=0, filtro="aleat"):
    """Quadro valido para qualquer op. Na op 1, 'tipo' gera os residuos."""
    if op == 1:
        residuos = conteudo(tipo, w, h, rng)
        return novo(1, 0, w, h,
                    corpo_png(w, h, filtros_para(filtro, h, rng), residuos))
    return novo(op, r if op in (2, 4) else 0, w, h, conteudo(tipo, w, h, rng))


# ---------------------------------------------------------------- lotes

def dimensoes_degeneradas():
    pares = [(1, 1), (1, 2), (1, 3), (1, 17), (1, 300), (1, 2048), (2, 1),
             (3, 1), (17, 1), (300, 1), (2048, 1), (2, 2), (2, 300),
             (300, 2), (2, 2048), (2048, 2), (3, 3)]
    m = [7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65]
    x = [127, 128, 255, 256, 257, 288, 511]
    pares += [(v, 3) for v in m] + [(3, v) for v in m]
    pares += [(a, b) for a in m for b in m]
    pares += [(v, 2) for v in x] + [(2, v) for v in x] + [(v, v) for v in x]
    pares += [(v, 1) for v in x] + [(1, v) for v in x]
    return pares


def lote_misto(rng, n, teto=MAX_PIXELS, ops=OPS, alternado=False):
    """n quadros com tamanhos sorteados; soma de pixels <= teto.

    alternado=True alterna quadros grandes e pequenos e operacoes em ciclo.
    """
    quadros = []
    usado = 0
    for i in range(n):
        restam = n - i
        orc = max(1, (teto - usado) // restam)
        grande = (i % 2 == 1) if alternado else (rng.random() < 0.5)
        if grande:
            w = min(rng.choice((2048, 1500, 1024, 640, 333, 1025)), orc, MAX_DIM)
            h = rng.randint(1, max(1, min(MAX_DIM, orc // w)))
        else:
            w = min(rng.randint(1, 40), orc)
            h = rng.randint(1, max(1, min(40, orc // w)))
        op = ops[i % len(ops)] if alternado else rng.choice(ops)
        quadros.append(quadro_img(op, w, h, rng.choice(CONTEUDOS), rng,
                                  r=rng.randrange(64),
                                  filtro=rng.choice(FILTROS)))
        usado += w * h
    assert usado <= teto
    return quadros


def lote_validacao(rng, op=None, n=400, lado=9):
    """Quadros minusculos (para forca bruta). Inclui r grande com imagens pequenas."""
    quadros = []
    for _ in range(n):
        o = op or rng.choice(OPS)
        w = rng.randint(1, lado)
        h = rng.randint(1, lado)
        r = rng.choice((0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 63)) if o in (2, 4) else 0
        quadros.append(quadro_img(o, w, h, rng.choice(CONTEUDOS), rng, r=r,
                                  filtro=rng.choice(FILTROS)))
    return quadros


def suite_correcao(seed=1):
    rng = random.Random(seed)
    casos = [Caso("exemplo", EXEMPLO_ENTRADA, frozenset({1, 5})),
             Caso("vazia", b"", frozenset())]

    # dimensoes degeneradas e em torno de multiplos de 8/16/32/64 e 127..511
    dims = dimensoes_degeneradas()
    for op in OPS:
        qs = [quadro_img(op, w, h, CONTEUDOS[i % len(CONTEUDOS)], rng,
                         r=rng.randrange(64), filtro=FILTROS[i % len(FILTROS)])
              for i, (w, h) in enumerate(dims)]
        casos += empacotar(qs, "degenerado/op%d" % op)

    # todos os raios 0..63, imagens menores, iguais e maiores que a janela
    for op in (2, 4):
        qs = []
        for r in range(64):
            tams = (max(1, 2 * r - 1), 2 * r + 1, 2 * r + 3)
            for i, w in enumerate(tams):
                for j, h in enumerate(tams):
                    qs.append(quadro_img(op, w, h,
                                         CONTEUDOS[(r + i + j) % len(CONTEUDOS)],
                                         rng, r=r))
        casos += empacotar(qs, "raios/op%d" % op)

    # conteudos variados em cada operacao
    for op in OPS:
        qs = []
        for k, tipo in enumerate(CONTEUDOS):
            for (w, h) in [(300, 200), (257, 513), (1, 700), (700, 1),
                           (2048, 33), (64, 64)]:
                qs.append(quadro_img(op, w, h, tipo, rng, r=rng.randrange(64),
                                     filtro=FILTROS[k % len(FILTROS)]))
        casos += empacotar(qs, "conteudo/op%d" % op)

    # op 1: cada filtro, com varios residuos
    qs = []
    for filt in FILTROS:
        for tipo in ("aleat", "suave_ruido", "blocos", "meias"):
            for (w, h) in [(1, 1), (300, 200), (2048, 20), (37, 600),
                           (1, 2048), (2048, 1)]:
                qs.append(quadro_img(1, w, h, tipo, rng, filtro=filt))
    casos += empacotar(qs, "png/filtros")

    # lotes mistos de 64 quadros, aleatorios e alternando grandes/pequenos
    for k in range(3):
        casos += empacotar(lote_misto(rng, MAX_QUADROS, teto=1 << 21),
                           "misto/%d" % k)
    casos += empacotar(lote_misto(rng, MAX_QUADROS, alternado=True),
                       "misto/alternado")
    pequenos = [(1, 1), (2, 1), (1, 2), (3, 3)]
    qs = [quadro_img(OPS[i % len(OPS)], pequenos[i % 4][0], pequenos[i % 4][1],
                     rng.choice(CONTEUDOS), rng, r=rng.randrange(64))
          for i in range(MAX_QUADROS)]
    casos += empacotar(qs, "misto/64_pequenos")

    # limite de pixels por processo (8.388.608 exatos), um lote por operacao
    variantes = ([(2048, 2048), (2048, 2048)],
                 [(2048, 1024), (2048, 1024), (1024, 2048), (1024, 2048)])
    for op, k in ((2, 0), (4, 1), (5, 0)):
        var = variantes[k]
        qs = [quadro_img(op, w, h, CONTEUDOS[(op + i) % len(CONTEUDOS)],
                         rng, r=63 if op in (2, 4) else 0)
              for i, (w, h) in enumerate(var)]
        casos += empacotar(qs, "limite/op%d" % op)

    # W ou H = 2048
    qs = []
    for op in OPS:
        for (w, h) in [(2048, 1), (2048, 2), (2048, 3), (2048, 257),
                       (1, 2048), (2, 2048), (3, 2048), (257, 2048)]:
            qs.append(quadro_img(op, w, h, rng.choice(CONTEUDOS), rng,
                                 r=rng.randrange(64), filtro=rng.choice(FILTROS)))
    casos += empacotar(qs, "bordas2048")

    # adversarial: faixas 0|255 com janelas grandes (overflow de acumulador)
    for op in (2, 3, 4):
        qs = [quadro_img(op, w, h, "meias", rng, r=r)
              for (w, h, r) in [(2048, 600, 63), (700, 500, 63), (300, 2048, 63),
                                (1024, 259, 31), (2048, 260, 1)]]
        casos += empacotar(qs, "meias/op%d" % op)

    # op 5: nenhum zero, um zero em canto/centro, esparsos, tudo zero
    qs = []
    for (w, h) in [(1, 1), (5, 3), (300, 280), (513, 257), (257, 513), (1000, 300)]:
        qs.append(novo(5, 0, w, h, conteudo("nao_zero", w, h, rng)))
    for (w, h) in [(300, 280), (257, 513), (513, 257), (256, 300)]:
        for pos in posicoes_marcantes(w, h):
            qs.append(novo(5, 0, w, h, imagem_com_zeros(w, h, [pos], rng)))
    for den in (2, 8, 64, 500, 20000):
        for (w, h) in [(1000, 1000)] + ([(2048, 700)] if den in (8, 20000) else []):
            qs.append(novo(5, 0, w, h, esparsos(w, h, (w * h) // den, rng)))
    for k in (1, 2, 4):
        qs.append(novo(5, 0, 300, 280, esparsos(300, 280, k, rng)))
        qs.append(novo(5, 0, 513, 257, esparsos(513, 257, k, rng)))
    for (w, h) in [(1, 1), (300, 280), (2048, 4)]:
        qs.append(novo(5, 0, w, h, bytes(w * h)))
    casos += empacotar(qs, "op5/especiais")

    return casos


def lotes_desempenho(seed=777):
    """Lotes de ~4M pixels, 2 a 6 quadros, um conjunto por operacao."""
    rng = random.Random(seed)
    alvo = 4000000
    casos = []

    def lote(nome, op, fazer, w):
        nq_min = max(2, math.ceil(alvo / (w * MAX_DIM)))
        nq = rng.randint(nq_min, 6)
        h = min(MAX_DIM, alvo // (nq * w))
        qs = [fazer(w, h) for _ in range(nq)]
        return Caso(nome, codificar(qs), frozenset({op}))

    larguras = (2048, 1500, 1024, 640)

    # op 1: filtros aleatorios e ciclicos, dados suaves e aleatorios
    for k, (filt, tipo) in enumerate([("aleat", "suave_ruido"),
                                      ("aleat", "aleat"),
                                      ("ciclico", "suave_ruido"),
                                      ("ciclico", "aleat")]):
        w = larguras[k % len(larguras)]
        casos.append(lote("perf/op1/%s-%s/W%d" % (filt, tipo, w), 1,
                          lambda ww, hh, f=filt, t=tipo: quadro_img(
                              1, ww, hh, t, rng, filtro=f), w))

    # op 2 e op 4: raios 1,3,7,15,31,63
    for op in (2, 4):
        for k, r in enumerate((1, 3, 7, 15, 31, 63)):
            w = larguras[k % len(larguras)]
            tipo = "aleat" if r % 2 else "suave_ruido"
            casos.append(lote("perf/op%d/r%d/W%d" % (op, r, w), op,
                              lambda ww, hh, o=op, rr=r, t=tipo: quadro_img(
                                  o, ww, hh, t, rng, r=rr), w))

    # op 3: Sobel sobre suave, aleatorio, blocos e gradiente
    for k, tipo in enumerate(("suave_ruido", "aleat", "blocos", "gradiente")):
        w = larguras[k % len(larguras)]
        casos.append(lote("perf/op3/%s/W%d" % (tipo, w), 3,
                          lambda ww, hh, t=tipo: quadro_img(3, ww, hh, t, rng),
                          w))

    # op 5: densidades de zeros variadas e poucas fontes
    for k, (nome, den) in enumerate((("1-8", 8), ("1-500", 500),
                                     ("1-20000", 20000), ("4fontes", None))):
        w = larguras[k % len(larguras)]

        def fazer5(ww, hh, d=den):
            n = ww * hh
            k_zeros = 4 if d is None else n // d
            return novo(5, 0, ww, hh, esparsos(ww, hh, k_zeros, rng))

        casos.append(lote("perf/op5/%s/W%d" % (nome, w), 5, fazer5, w))

    return casos
