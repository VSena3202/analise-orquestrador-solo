#!/usr/bin/env python3
"""Suíte de testes do programa de quadros (ops 1..5).

Uso:
  python3 tests/run_tests.py [--bin /tmp/camera] [--build] [--quick] [--op N]

  --build  compila antes com o comando exato (da raiz do projeto):
           nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc
           -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
  --quick  pula os quadros 2048x2048
  --op N   restringe a suíte à operação N

Saída esperada vem das referências em tests/reference.py (rápidas), com
verificação cruzada contra a implementação ingênua quando o custo cabe.
Sementes fixas: toda falha informa a semente do quadro.
"""

import argparse
import os
import random
import subprocess
import sys
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import reference as R  # noqa: E402

BASE_SEED = 20261225
RUN_TIMEOUT = 60          # segundos por execução do binário
SUITE_BUDGET = 270        # segundos; acima disso o restante não é executado
CHUNK_PATTERN = (1, 7, 4093)
BUILD_CMD = ["nim", "c", "--skipUserCfg:on", "--skipParentCfg:on",
             "--skipProjCfg:on", "--mm:arc", "-d:useMalloc", "-d:danger",
             "--opt:speed", "--hints:off", "--out:/tmp/camera", "main.nim"]
RADII = (0, 1, 2, 3, 7, 15, 31, 63)


# ---------------------------------------------------------------------------
# Construção dos casos
# ---------------------------------------------------------------------------

class Case:
    def __init__(self, name, frames, data=None, expected=None, chunks=None):
        self.name = name
        self.frames = frames
        self.data = R.encode_stream(frames) if data is None else data
        if expected is None:
            expected = b"".join(f.expected() for f in frames)
        self.expected = expected
        self.chunks = chunks


class Factory:
    """Gera quadros com semente determinística; ignora ops fora do filtro."""

    def __init__(self, ops, quick):
        self.ops = ops
        self.quick = quick
        self.counter = 0
        self.cross_ok = 0
        self.cross_skipped = 0

    def want(self, op):
        return self.ops is None or op in self.ops

    def frame(self, op, W, H, kind="natural", r=0, filt="mixed", raw=False,
              img=None):
        if not self.want(op):
            return None
        self.counter += 1
        seed = BASE_SEED + self.counter
        rng = random.Random(seed)
        fr = R.make_frame(op, W, H, rng, kind=kind, r=r, filt=filt, raw=raw,
                          seed=seed, img=img)
        return fr


def _keep(frames):
    return [f for f in frames if f is not None]


def _cross(fac, frames):
    for f in frames:
        ok = R.cross_check(f)
        if ok:
            fac.cross_ok += 1
        else:
            fac.cross_skipped += 1


def build_cases(ops, quick):
    fac = Factory(ops, quick)
    cases = []

    def add(name, frames, check=True, **kw):
        frames = _keep(frames)
        if not frames and kw.get("data") is None:
            return
        if check:
            _cross(fac, frames)
        cases.append(Case(name, frames, **kw))

    # 1. Exemplo do enunciado (saída literal, não da referência)
    ex = R.parse_stream(R.EXAMPLE_IN)
    ex_frames, ex_out, off = [], [], 0
    for f in ex:
        seg = R.EXAMPLE_OUT[off:off + f.px]
        off += f.px
        if fac.want(f.op):
            f.seed, f.kind = 0, "exemplo"
            ex_frames.append(f)
            ex_out.append(seg)
    assert off == len(R.EXAMPLE_OUT)
    add("exemplo do enunciado", ex_frames, check=False,
        data=R.encode_stream(ex_frames), expected=b"".join(ex_out))

    # 2. Entrada vazia
    cases.append(Case("entrada vazia", [], data=b"", expected=b""))

    # 3. 1x1: valores de borda e aleatórios, todas as ops e raios
    for op in range(1, 6):
        if not fac.want(op):
            continue
        frames = []
        vals = [0, 1, 127, 128, 254, 255] + [random.Random(op * 97 + i).randrange(256)
                                             for i in range(4)]
        for v in vals:
            img = bytes([v])
            if op == 1:
                for f in range(5):
                    frames.append(fac.frame(1, 1, 1, img=img, filt=f))
            elif op in (2, 4):
                for r in (0, 1, 2, 63):
                    frames.append(fac.frame(op, 1, 1, img=img, r=r))
            else:
                frames.append(fac.frame(op, 1, 1, img=img))
        add("1x1 op%d" % op, frames)

    # 4. 1xN e Nx1
    NS = [2, 3, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129,
          255, 256, 257]
    kinds = R.KINDS
    for op in range(1, 6):
        frames = []
        for i, N in enumerate(NS):
            for j, (W, H) in enumerate(((1, N), (N, 1))):
                kind = kinds[(i + j) % len(kinds)]
                if op in (2, 4):
                    for r in (0, 1, 3, 63):
                        frames.append(fac.frame(op, W, H, kind=kind, r=r))
                else:
                    fsel = (i + j) % 6
                    filt = "mixed" if fsel == 5 else fsel
                    frames.append(fac.frame(op, W, H, kind=kind, filt=filt))
        add("1xN e Nx1 op%d" % op, frames)

    # 5. Larguras/alturas em torno de 8/16/32/64/128 (±1), todas as combinações
    D = (7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129)
    combos = [(W, H) for W in D for H in D]
    for op in range(1, 6):
        frames = []
        for i, (W, H) in enumerate(combos):
            kind = kinds[i % len(kinds)]
            r = RADII[(i * 7) % len(RADII)] if op in (2, 4) else 0
            fsel = i % 6
            filt = "mixed" if fsel == 5 else fsel
            frames.append(fac.frame(op, W, H, kind=kind, r=r, filt=filt))
        add("tamanhos 8/16/32/64/128 +-1 op%d" % op, frames)

    # 6. Todos os raios 0..63: janelas maiores e menores que a imagem
    SMALL = [(5, 3), (1, 9), (9, 1), (20, 11), (40, 30), (100, 50)]
    LARGE = [(130, 140), (300, 20), (20, 300)]
    for op in (2, 4):
        frames = []
        for r in range(64):
            for k, (W, H) in enumerate(SMALL + LARGE):
                kind = kinds[(r + k) % len(kinds)]
                frames.append(fac.frame(op, W, H, kind=kind, r=r))
        add("raios 0..63 (menores e maiores que a janela) op%d" % op, frames)

    # 7. Filtros da op 1: isolados, mistos e resíduos aleatórios
    SIZES = [(1, 1), (2, 2), (17, 9), (64, 33), (130, 7), (7, 130), (255, 3),
             (3, 255), (128, 128)]
    frames = []
    for f in range(5):
        for k, (W, H) in enumerate(SIZES):
            frames.append(fac.frame(1, W, H, kind=kinds[(f + k) % len(kinds)],
                                    filt=f))
    add("op1 filtro isolado 0..4", frames)

    rsz = random.Random(BASE_SEED + 1)
    frames = []
    for k in range(100):
        W, H = rsz.randint(1, 80), rsz.randint(1, 80)
        frames.append(fac.frame(1, W, H, kind=kinds[k % len(kinds)], filt="mixed"))
    add("op1 filtros mistos por linha", frames)

    frames = []
    for k in range(200):
        W, H = rsz.randint(1, 40), rsz.randint(1, 40)
        frames.append(fac.frame(1, W, H, raw=True))  # resíduos aleatórios
    add("op1 resíduos e filtros aleatórios", frames)

    # 8. Paeth exaustivo sobre valores extremos (2x2, pixel (1,1) com filtro 4)
    E = (0, 1, 2, 127, 128, 129, 253, 254, 255)
    frames = []
    for A in E:
        for B in E:
            for C in E:
                P = R.paeth(A, B, C)
                # pixel (1,1) tem vizinhos A (esq.), B (acima), C (diagonal) e
                # resíduo zero, então a saída correta é exatamente a imagem.
                img = bytes([C, B, A, P])
                fr = fac.frame(1, 2, 2, img=img, filt=[0, 4])
                if fr is not None:
                    assert fr.expected() == img, fr.describe()
                    frames.append(fr)
    add("Paeth exaustivo sobre extremos", frames)

    # 9. Empates da média: S/n = k + 0.5 deve arredondar para cima
    if fac.want(2):
        frames = []
        for a in range(256):
            b = (a + 1) & 255
            fr = fac.frame(2, 2, 1, img=bytes([a, b]), r=1)
            frames.append(fr)
        for fr in frames:
            a, b = fr.body
            assert fr.expected() == bytes([(a + b + 1) // 2]) * 2, fr.describe()
        add("empates da média (pares a+b ímpar, 256 casos)", frames)

        rt = random.Random(BASE_SEED + 2)
        frames = []
        ties = 0
        for k in range(300):
            W, H = [(2, 2), (1, 2), (2, 1), (2, 3), (3, 2), (4, 4)][k % 6]
            r = [1, 2][k % 2]
            fr = fac.frame(2, W, H, kind="noise", r=r)
            ties += R.count_mean_ties(W, H, r, fr.body)
            frames.append(fr)
        assert ties > 0, "gerador sem empates da média"
        add("empates da média (pequenos, aleatórios)", frames)

    # 10. Op 5: fontes a mais de 255 px, H > 600, sem fontes, saturação
    if fac.want(5):
        frames = []

        def one_zero(W, H, zy, zx):
            img = bytearray(b"\xff") * (W * H)
            img[zy * W + zx] = 0
            return bytes(img)

        for (W, H, zy, zx) in [(700, 1, 0, 0), (700, 1, 0, 699), (1, 700, 0, 0),
                               (1, 700, 699, 0), (2, 701, 0, 0), (2, 701, 700, 1),
                               (3, 650, 325, 1), (300, 3, 1, 0), (1, 1, 0, 0),
                               (300, 1, 0, 299), (255, 2, 0, 0), (256, 2, 0, 0)]:
            frames.append(fac.frame(5, W, H, img=one_zero(W, H, zy, zx)))
        frames.append(fac.frame(5, 1, 1, img=b"\xff"))
        frames.append(fac.frame(5, 1, 1, img=b"\x01"))
        rnz = random.Random(BASE_SEED + 3)
        for k in range(30):
            W, H = rnz.randint(1, 300), rnz.randint(1, 300)
            frames.append(fac.frame(5, W, H, kind="nonzero"))
        frames.append(fac.frame(5, 700, 2, kind="nonzero"))
        frames.append(fac.frame(5, 1, 2048, kind="nonzero"))
        frames.append(fac.frame(5, 500, 600, kind="sparse255"))
        frames.append(fac.frame(5, 1, 2048, img=one_zero(1, 2048, 1000, 0)))
        frames.append(fac.frame(5, 2048, 1, img=one_zero(2048, 1, 0, 1500)))
        add("op5 fontes distantes, H>600, sem fontes, saturação", frames)

    # 11. Lotes mistos de 64 quadros (tamanhos decrescentes, crescentes, aleatórios)
    rl = random.Random(BASE_SEED + 4)

    def mixed_frame(i, W, H):
        op = rl.randint(1, 5)
        r = rl.randrange(64) if op in (2, 4) else 0
        kind = rl.choice(kinds)
        return fac.frame(op, W, H, kind=kind, r=r, filt="mixed")

    dec = []
    for i in range(64):
        W = max(1, 256 - 4 * i)
        H = max(1, 200 - 3 * i)
        dec.append(mixed_frame(i, W, H))
    add("lote misto 64 quadros, tamanhos decrescentes", dec)

    inc = []
    for i in range(64):
        W = max(1, 256 - 4 * (63 - i))
        H = max(1, 200 - 3 * (63 - i))
        inc.append(mixed_frame(i, W, H))
    add("lote misto 64 quadros, tamanhos crescentes", inc)

    rnd = []
    for i in range(64):
        rnd.append(mixed_frame(i, rl.randint(1, 150), rl.randint(1, 150)))
    add("lote misto 64 quadros, tamanhos aleatórios", rnd)

    carry = []
    shapes = [(200, 3), (1, 5), (37, 1), (2, 64), (129, 2), (1, 1), (64, 64),
              (5, 300)]
    for i in range(64):
        W, H = shapes[i % len(shapes)]
        carry.append(fac.frame(1, W, H, kind=kinds[i % len(kinds)], filt="mixed"))
    add("op1 resíduo de quadros anteriores (larguras alternadas)", carry)

    # 12. Entrada por pipe fragmentada (pedaços ímpares)
    small = [mixed_frame(i, rl.randint(1, 30), rl.randint(1, 30)) for i in range(24)]
    add("pipe em pedaços de 1 byte", small, chunks=(1,))
    add("pipe em pedaços de 7 bytes", small, chunks=(7,))
    add("pipe em pedaços de 4093 bytes", dec, chunks=(4093,))
    add("pipe em pedaços 1,7,4093 (lote misto)", rnd, chunks=CHUNK_PATTERN)

    # 13. Faixas 2048x1 e 1x2048
    frames = []
    for op in range(1, 6):
        for (W, H) in ((2048, 1), (1, 2048)):
            if op in (2, 4):
                for r in (0, 1, 63):
                    frames.append(fac.frame(op, W, H, kind="natural", r=r))
                    frames.append(fac.frame(op, W, H, kind="noise", r=r))
            elif op == 1:
                frames.append(fac.frame(1, W, H, kind="natural", filt="mixed"))
                frames.append(fac.frame(1, W, H, raw=True))
            else:
                frames.append(fac.frame(op, W, H, kind="sparse0"))
                frames.append(fac.frame(op, W, H, kind="natural"))
    add("faixas 2048x1 e 1x2048", frames)

    # 14. Quadros 2048x2048, um por op (usa referência rápida; --quick pula)
    if not quick:
        big = []
        nat = R.make_image("natural", random.Random(BASE_SEED + 5), 2048, 2048)
        if fac.want(1):
            big.append(fac.frame(1, 2048, 2048, img=nat, filt="mixed"))
        if fac.want(2):
            big.append(fac.frame(2, 2048, 2048, img=nat, r=63))
        if fac.want(3):
            big.append(fac.frame(3, 2048, 2048, img=nat))
        if fac.want(4):
            big.append(fac.frame(4, 2048, 2048, kind="noise", r=63))
        if fac.want(5):
            img5 = bytearray(b"\xff") * (2048 * 2048)
            for i in random.Random(BASE_SEED + 6).sample(range(2048 * 2048), 4000):
                img5[i] = 0
            big.append(fac.frame(5, 2048, 2048, img=bytes(img5)))
        for fr in _keep(big):
            cases_frames = [fr]
            add("quadro 2048x2048 op%d" % fr.op, cases_frames)
    return cases, fac


# ---------------------------------------------------------------------------
# Execução
# ---------------------------------------------------------------------------

def run_bin(binp, data, chunks=None, timeout=RUN_TIMEOUT):
    """Executa o binário. Retorna (rc, stdout, stderr, expirou)."""
    if chunks is None:
        try:
            p = subprocess.run([binp], input=data, stdout=subprocess.PIPE,
                               stderr=subprocess.PIPE, timeout=timeout)
        except subprocess.TimeoutExpired:
            return None, b"", b"", True
        return p.returncode, p.stdout, p.stderr, False

    p = subprocess.Popen([binp], stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    box = {}

    def drain(stream, key):
        box[key] = stream.read()

    t_out = threading.Thread(target=drain, args=(p.stdout, "out"))
    t_err = threading.Thread(target=drain, args=(p.stderr, "err"))
    t_out.start()
    t_err.start()
    expired = {"flag": False}

    def kill():
        expired["flag"] = True
        p.kill()

    timer = threading.Timer(timeout, kill)
    timer.start()
    try:
        pos = 0
        i = 0
        while pos < len(data):
            n = chunks[i % len(chunks)]
            i += 1
            try:
                p.stdin.write(data[pos:pos + n])
                p.stdin.flush()
            except (BrokenPipeError, OSError):
                break
            pos += n
        try:
            p.stdin.close()
        except (BrokenPipeError, OSError):
            pass
        p.wait()
    finally:
        timer.cancel()
    t_out.join()
    t_err.join()
    return p.returncode, box.get("out", b""), box.get("err", b""), expired["flag"]


def describe_failure(case, rc, out, err, expired):
    lines = []
    if expired:
        lines.append("  tempo excedido (> %ds)" % RUN_TIMEOUT)
    elif rc != 0:
        lines.append("  código de saída %s; stderr: %r" % (rc, err[-300:]))
    if out == case.expected:
        return lines
    if len(out) != len(case.expected):
        lines.append("  tamanho da saída: obtido %d bytes, esperado %d"
                     % (len(out), len(case.expected)))
    off = 0
    bad = 0
    first = None
    for idx, f in enumerate(case.frames):
        n = f.px
        e = case.expected[off:off + n]
        g = out[off:off + n]
        if e != g:
            bad += 1
            if first is None:
                i = next(k for k in range(n) if k >= len(g) or g[k] != e[k])
                first = (idx, f, i, e[i], g[i] if i < len(g) else None)
        off += n
    if first is None:
        lines.append("  saída com bytes extras ou faltantes após o último quadro")
    else:
        idx, f, i, exp_b, got_b = first
        lines.append("  quadro #%d de %d: %s" % (idx, len(case.frames), f.describe()))
        lines.append("  primeira diferença em (x=%d, y=%d): esperado=%d obtido=%s"
                     % (i % f.W, i // f.W, exp_b,
                        "ausente" if got_b is None else got_b))
        lines.append("  quadros com erro neste lote: %d" % bad)
    return lines


def self_check_line():
    try:
        n = R.self_check()
    except AssertionError as exc:
        raise SystemExit("autoverificação da referência FALHOU: %s" % exc)
    return "referência: naive == rápida e exemplo OK (%d verificações)" % n


def build_binary():
    print("compilando: " + " ".join(BUILD_CMD))
    try:
        p = subprocess.run(BUILD_CMD, cwd=ROOT, timeout=600,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    except subprocess.TimeoutExpired:
        print("falha: compilação excedeu 600 s")
        return False
    if p.returncode != 0:
        print("falha na compilação (código %d):" % p.returncode)
        print(p.stdout.decode("utf-8", "replace")[-2000:])
        return False
    print("compilação OK")
    return True


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--bin", default="/tmp/camera", help="caminho do binário")
    ap.add_argument("--build", action="store_true", help="compila antes de testar")
    ap.add_argument("--quick", action="store_true", help="pula quadros 2048x2048")
    ap.add_argument("--op", type=int, choices=(1, 2, 3, 4, 5),
                    help="restringe a uma operação")
    args = ap.parse_args()

    t_start = time.time()
    if args.build:
        if args.bin != "/tmp/camera":
            print("aviso: --build compila em /tmp/camera; --bin=%s não é recompilado"
                  % args.bin)
        if not build_binary():
            return 1

    if not os.path.isfile(args.bin):
        print("binário não encontrado: %s" % args.bin)
        return 1

    print(self_check_line())
    ops = None if args.op is None else {args.op}
    cases, fac = build_cases(ops, args.quick)
    n_frames = sum(len(c.frames) for c in cases)
    in_bytes = sum(len(c.data) for c in cases)
    print("casos: %d; quadros: %d; entrada: %d bytes; verificação cruzada "
          "naive x rápida: %d quadros (%d grandes demais, só rápida)"
          % (len(cases), n_frames, in_bytes, fac.cross_ok, fac.cross_skipped))
    if args.quick:
        print("--quick: quadros 2048x2048 pulados")
    if args.op:
        print("restrito à op %d" % args.op)
    print("binário: %s" % args.bin)

    failures = []
    ran = 0
    skipped = 0
    t_run = time.time()
    for case in cases:
        if time.time() - t_start > SUITE_BUDGET:
            skipped += 1
            failures.append((case.name, ["  não executado: limite de tempo da suíte"]))
            continue
        t0 = time.time()
        rc, out, err, expired = run_bin(args.bin, case.data, case.chunks)
        dt = time.time() - t0
        ran += 1
        if rc == 0 and not expired and out == case.expected:
            print("  [ok]    %-55s %4d quadros  %6.2fs" % (case.name, len(case.frames), dt))
        else:
            print("  [FALHA] %-55s %4d quadros  %6.2fs" % (case.name, len(case.frames), dt))
            detail = describe_failure(case, rc, out, err, expired)
            failures.append((case.name, detail))
            for line in detail:
                print(line)

    total = time.time() - t_start
    print("-" * 78)
    print("resumo: %d casos executados, %d com falha, %d não executados, "
          "%.1fs (geração %.1fs, execução %.1fs)"
          % (ran, len(failures) - skipped, skipped, total,
             t_run - t_start, time.time() - t_run))
    if failures:
        print("FALHOU")
        return 1
    print("TODOS OS TESTES PASSARAM")
    return 0


if __name__ == "__main__":
    sys.exit(main())
