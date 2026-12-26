#!/usr/bin/env python3
"""Testes reproduzíveis: compara o programa com tests/referencia.nim.
Uso: python3 tests/testar.py [--medir]   (a partir de qualquer pasta)"""
import os, random, re, struct, subprocess, sys, tempfile, time

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TMP = tempfile.mkdtemp(prefix="camera_")
FLAGS = ["--skipUserCfg:on", "--skipParentCfg:on", "--skipProjCfg:on", "--mm:arc",
         "-d:useMalloc", "-d:danger", "--opt:speed", "--hints:off"]
CAM, REF = TMP + "/camera", TMP + "/ref"
rnd = random.Random(20240607)


def compilar(fonte, destino):
    subprocess.run(["nim", "c", *FLAGS, "--nimcache:" + destino + "_c",
                    "--out:" + destino, fonte], cwd=RAIZ, check=True)


def pixels(n, w, modo):
    if modo == 0: return rnd.randbytes(n)
    if modo == 1: return bytes([rnd.choice((0, 255))]) * n
    if modo == 2:  # binário de alto contraste
        return rnd.randbytes(n).translate(bytes(255 * (i & 1) for i in range(256)))
    if modo == 3:  # gradiente com ruído
        z = rnd.randbytes(n)
        return bytes(((i % w) // 3 + (i // w) // 2 + (z[i] & 7)) & 255 for i in range(n))
    if modo == 4:  # sem zeros, com raras fontes
        b = bytearray(rnd.randbytes(n).replace(b"\0", b"\1"))
        for _ in range(rnd.randrange(4)): b[rnd.randrange(n)] = 0
        return bytes(b)
    if modo == 5: return b"\xff" * n
    v = rnd.randrange(256)  # quase constante: exercita empates da média
    return rnd.randbytes(n).translate(bytes(min(255, v + (i & 1)) for i in range(256)))


def quadro(op, w, h, r=0, modo=0, filtro=None):
    cab = struct.pack("<BBHH", op, r if op in (2, 4) else 0, w, h)
    if op != 1: return cab + pixels(w * h, w, modo)
    d = pixels(w * h, w, modo)
    return cab + b"".join(
        bytes([rnd.randrange(5) if filtro is None else filtro]) + d[y * w:y * w + w]
        for y in range(h))


def executar(exe, dados):
    p = subprocess.run([exe], input=dados, stdout=subprocess.PIPE, timeout=120)
    assert p.returncode == 0, p.returncode
    return p.stdout


total = 0


def conferir(nome, quadros):
    global total
    for i in range(0, len(quadros), 64):
        lote = b"".join(quadros[i:i + 64])
        a, b = executar(CAM, lote), executar(REF, lote)
        total += len(quadros[i:i + 64])
        if a != b:
            for q in quadros[i:i + 64]:
                x, y = executar(CAM, q), executar(REF, q)
                if x != y:
                    k = next((j for j in range(min(len(x), len(y))) if x[j] != y[j]), -1)
                    w = q[2] | q[3] << 8
                    sys.exit(f"FALHA {nome}: cab={tuple(q[:6])} w={w} h={q[4]|q[5]<<8} "
                             f"tam={len(x)}/{len(y)} x={k%w} y={k//w} {x[k]}!={y[k]}")
            sys.exit(f"FALHA {nome}: só ocorre no lote")
    print("ok", nome, flush=True)


def testar_divisao():
    """Prova exaustiva: basta conferir n = kA-1 e n = kA, pois a conta é monótona."""
    f32 = lambda v: struct.unpack("<f", struct.pack("<f", v))[0]
    for a in sorted({i * j for i in range(1, 128) for j in range(1, 128)} - {1}):
        inv = struct.unpack("<f", struct.pack("<i", struct.unpack("<i", struct.pack("<f", 1 / a))[0] + 1))[0]
        for k in range(1, 256):
            assert int(f32((k * a - 1) * inv)) == k - 1 and int(f32(k * a * inv)) == k, (a, k)
    for a in range(2, 256):  # espelha prepararTabelas
        s, mais = a.bit_length() - 1, 0
        if a == 2: m, mais = 65535, 1
        elif a & (a - 1) == 0: m, s = 32768, s - 1
        else:
            t = 65536 << s
            m = -(-t // a)
            if m * a - t > 1 << s: m, mais = m - 1, 1
        assert m < 65536 and s >= 1 and 255 * a + a // 2 + mais < 65536
        for n in range(255 * a + a // 2 + 1):
            assert ((((n + mais) * m) >> 16) * (65536 >> s)) >> 16 == n // a, (a, n)
    print("ok divisões exatas", flush=True)


def testar():
    testar_divisao()
    ex = bytes.fromhex("01000300010001FF0203" "05000400010007000209")
    assert executar(CAM, ex).hex() == "ff010401000102"
    assert executar(CAM, b"") == b""
    modos = range(7)
    for op in range(1, 6):
        qs = [quadro(op, w, h, rnd.choice((0, 1, 2, 3, 7, 8, 63)), rnd.choice(modos))
              for w in list(range(1, 20)) + [31, 32, 33, 63, 64, 65, 66] for h in (1, 2, 3, 4, 5, 31, 32, 33, 34, 65)]
        conferir(f"op{op} dimensões pequenas", qs)
        qs = [quadro(op, rnd.randrange(1, 200), rnd.randrange(1, 300),
                     rnd.randrange(64), rnd.choice(modos)) for _ in range(400)]
        conferir(f"op{op} aleatórios", qs)
        for w, h in ((2048, 1), (1, 2048), (2047, 700), (2048, 2048), (1025, 1500), (33, 2048)):
            conferir(f"op{op} {w}x{h}", [quadro(op, w, h, rnd.choice((2, 5, 31, 63)), 0 if op != 5 else 4)])
    for f in range(5):
        conferir(f"filtro {f}", [quadro(1, 300, 200, modo=m, filtro=f) for m in modos])
    for op in (2, 4):
        conferir(f"op{op} todos os raios", [quadro(op, 150 + r, 140, r, m) for r in range(64) for m in (0, 5, 6)])
    conferir("empates", [quadro(2, w, h, r, 6) for w in range(1, 9) for h in range(1, 9) for r in (1, 2, 3, 7, 63)])
    for _ in range(12):
        conferir("lote misto", [quadro(rnd.randrange(1, 6), rnd.randrange(1, 400), rnd.randrange(1, 300),
                                       rnd.randrange(64), rnd.choice(modos)) for _ in range(64)])
    lote = b"".join(quadro(op, 501, 403, 9) for op in range(1, 6))
    p = subprocess.Popen([CAM], stdin=subprocess.PIPE, stdout=subprocess.PIPE)
    import threading
    def alimentar():
        i = 0
        while i < len(lote):
            n = rnd.choice((1, 5, 7, 4096, 30011))
            p.stdin.write(lote[i:i + n]); p.stdin.flush(); i += n
        p.stdin.close()
    t = threading.Thread(target=alimentar); t.start()
    s = p.stdout.read(); t.join()
    assert p.wait() == 0 and s == executar(REF, lote)
    print("ok pipe fragmentado\nTODOS OS TESTES PASSARAM:", total, "quadros")


def medir():
    ks, nota, pico = (25, 45, 40, 100, 30), 0, 0
    dims = ((1024, 1024), (640, 480), (777, 513), (333, 700))
    for op, k in enumerate(ks, 1):
        lote = b"".join(quadro(op, w, h, r, 4 if op == 5 else m)
                        for (w, h), m in zip(dims, (0, 3, 2, 0)) for r in ((2, 12, 63) if op in (2, 4) else (0,)))
        arq = TMP + "/lote"
        open(arq, "wb").write(lote)
        assert executar(CAM, lote) == executar(REF, lote)
        n = sum(w * h for w, h in dims) * (3 if op in (2, 4) else 1)
        ini = time.time()
        with open(arq) as f:
            e = subprocess.run(["valgrind", "--tool=callgrind", f"--callgrind-out-file={TMP}/cg{op}", CAM],
                               stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True).stderr
        ir = int(re.search(r"Collected : (\d+)", e).group(1)) / n
        with open(arq) as f:
            subprocess.run(["valgrind", "--tool=massif", "--pages-as-heap=yes", f"--massif-out-file={TMP}/ms{op}", CAM],
                           stdin=f, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=True)
        mem = max(int(x) for x in re.findall(r"mem_heap_B=(\d+)", open(f"{TMP}/ms{op}").read()))
        pico = max(pico, mem)
        nota += 16 * k / (k + ir)
        print(f"op{op}: I={ir:.4f}  pontos={16*k/(k+ir):.4f}  pico={mem}  {time.time()-ini:.1f}s", flush=True)
    nota += 20 * min(1, 4 * 2**20 / pico)
    print(f"total estimado: {nota:.4f}/100  ({TMP})")


compilar("main.nim", CAM)
compilar("tests/referencia.nim", REF)
if "--medir" in sys.argv: medir()
else: testar()
