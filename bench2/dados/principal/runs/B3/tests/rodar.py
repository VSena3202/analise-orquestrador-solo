#!/usr/bin/env python3
"""Testes de corretude do processador de quadros (main.nim) contra o oraculo.

Fluxo:
  1. compila tests/referencia.nim e valida contra tests/forca_bruta.py;
  2. compila /work/main.nim com o comando oficial (ou usa --bin);
  3. roda a suite de gerar.suite_correcao() comparando byte a byte;
  4. opcionalmente (--aleatorio SEG) faz fuzz com lotes aleatorios.

Opcoes: --op N (so uma operacao), --bin CAMINHO, --rapido, --aleatorio SEG.
Codigo de saida diferente de zero se algo falhar.
Temporarios em tempfile.mkdtemp; removidos so quando tudo passa.
"""
import argparse
import os
import random
import shutil
import subprocess
import sys
import tempfile
import threading
import time

HERE = os.path.dirname(os.path.abspath(__file__))
RAIZ = os.path.dirname(HERE)
sys.path.insert(0, HERE)

import forca_bruta  # noqa: E402
import gerar  # noqa: E402

# Comando oficial (main.nim) e flags equivalentes para o oraculo.
FLAGS_OFICIAIS = ["--skipUserCfg:on", "--skipParentCfg:on", "--skipProjCfg:on",
                  "--mm:arc", "-d:useMalloc", "-d:danger", "--opt:speed",
                  "--hints:off"]
FLAGS_REFERENCIA = ["--skipUserCfg:on", "--skipParentCfg:on", "--skipProjCfg:on",
                    "--mm:arc", "-d:release", "--opt:speed", "--hints:off",
                    "--boundChecks:on", "--overflowChecks:on"]


def compilar(fonte, saida, cache, flags):
    """Compila fonte (relativa a RAIZ ou absoluta). Levanta RuntimeError."""
    cmd = ["nim", "c", *flags, "--out:" + saida, "--nimcache:" + cache, fonte]
    p = subprocess.run(cmd, cwd=RAIZ, capture_output=True, text=True)
    if p.returncode != 0:
        raise RuntimeError("falha ao compilar %s:\n%s" % (fonte, p.stdout[-3000:]
                                                          + p.stderr[-1000:]))
    return saida


def compilar_referencia(tmp):
    return compilar(os.path.join(HERE, "referencia.nim"),
                    os.path.join(tmp, "referencia"),
                    os.path.join(tmp, "nc_referencia"), FLAGS_REFERENCIA)


def compilar_main(tmp):
    return compilar("main.nim", os.path.join(tmp, "camera"),
                    os.path.join(tmp, "nc_main"), FLAGS_OFICIAIS)


def executar(binario, entrada, tmp, pipe, rng, timeout=300):
    """Roda binario com entrada por arquivo (pipe=False) ou por pipe em pedacos
    irregulares (pipe=True). Retorna (rc, stdout, texto_stderr)."""
    errp = os.path.join(tmp, "stderr.txt")
    with open(errp, "wb") as ferr:
        if not pipe:
            ep = os.path.join(tmp, "entrada.bin")
            with open(ep, "wb") as f:
                f.write(entrada)
            with open(ep, "rb") as fin:
                try:
                    p = subprocess.run([binario], stdin=fin,
                                       stdout=subprocess.PIPE, stderr=ferr,
                                       timeout=timeout)
                except subprocess.TimeoutExpired:
                    return -9, b"", "timeout"
            rc, out = p.returncode, p.stdout
        else:
            proc = subprocess.Popen([binario], stdin=subprocess.PIPE,
                                    stdout=subprocess.PIPE, stderr=ferr,
                                    bufsize=0)
            timer = threading.Timer(timeout, proc.kill)
            timer.start()
            mv = memoryview(entrada)

            def alimentar():
                pos = 0
                try:
                    while pos < len(mv):
                        k = (rng.randint(1, 37) if rng.random() < 0.6
                             else rng.randint(38, 65536))
                        pedaco = mv[pos:pos + k]
                        while len(pedaco):
                            n = proc.stdin.write(pedaco)
                            pedaco = pedaco[n:]
                        pos += k
                except OSError:
                    pass
                finally:
                    try:
                        proc.stdin.close()
                    except OSError:
                        pass

            th = threading.Thread(target=alimentar)
            th.start()
            out = proc.stdout.read()
            th.join()
            rc = proc.wait()
            timer.cancel()
    with open(errp, "rb") as f:
        err = f.read()[-2000:].decode("utf-8", "replace")
    return rc, out, err


def primeira_diferenca(a, b):
    """Indice do primeiro byte diferente (ou None se iguais). Busca binaria."""
    n = min(len(a), len(b))
    if a[:n] == b[:n]:
        return None if len(a) == len(b) else n
    lo, hi = 0, n  # prefixo lo igual, prefixo hi diferente
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if a[:mid] == b[:mid]:
            lo = mid
        else:
            hi = mid
    return hi - 1


def relatar(nome, quadros, esperado, obtido):
    """None se iguais; senao texto com quadro e posicao (x, y) da divergencia."""
    d = primeira_diferenca(esperado, obtido)
    if d is None:
        return None
    if d >= len(esperado):
        return ("caso %s: saida tem %d bytes a mais que o esperado (%d)"
                % (nome, len(obtido), len(esperado)))
    off = 0
    for i, q in enumerate(quadros):
        n = q.w * q.h
        if d < off + n:
            k = d - off
            got = ("%#04x" % obtido[d]) if d < len(obtido) else "fim da saida"
            return ("caso %s: quadro #%d op=%d r=%d W=%d H=%d, pos (x=%d, y=%d): "
                    "esperado %#04x, obtido %s"
                    % (nome, i, q.op, q.r, q.w, q.h, k % q.w, k // q.w,
                       esperado[d], got))
        off += n
    return "caso %s: divergencia fora dos quadros (byte %d)" % (nome, d)


def checar(nome, entrada, ref, binario, tmp, pipe, rng):
    """Roda referencia e programa; retorna None se OK ou texto do erro."""
    quadros = gerar.dividir(entrada)
    rc_r, esp, err_r = executar(ref, entrada, tmp, False, rng)
    if rc_r != 0:
        return "caso %s: referencia falhou (rc=%d): %s" % (nome, rc_r, err_r)
    rc, obt, err = executar(binario, entrada, tmp, pipe, rng)
    if rc != 0:
        return ("caso %s: programa saiu com rc=%d; stderr: %s"
                % (nome, rc, err.strip()[-500:]))
    return relatar(nome, quadros, esp, obt)


def validar_referencia(ref, op, tmp, rng):
    """Oraculo contra forca bruta em imagens minusculas. Retorna lista de erros."""
    erros = []
    if forca_bruta.processar_entrada(gerar.EXEMPLO_ENTRADA) != gerar.EXEMPLO_SAIDA:
        erros.append("forca bruta nao reproduz o exemplo do enunciado")
    rc, out, err = executar(ref, gerar.EXEMPLO_ENTRADA, tmp, False, rng)
    if rc != 0 or out != gerar.EXEMPLO_SAIDA:
        erros.append("referencia nao reproduz o exemplo do enunciado")
    total = 0
    for rodada in range(3):
        qs = gerar.lote_validacao(rng, op=op, n=400)
        total += len(qs)
        esperado = b"".join(forca_bruta.processar(q.op, q.r, q.w, q.h, q.corpo)
                            for q in qs)
        rc, out, err = executar(ref, gerar.codificar(qs), tmp, False, rng)
        if rc != 0:
            erros.append("referencia falhou na validacao (rc=%d): %s" % (rc, err))
            break
        msg = relatar("validacao-%d" % rodada, qs, esperado, out)
        if msg:
            erros.append("referencia x forca bruta: " + msg)
    return erros, total


def filtrar(casos, op, rapido):
    saida = []
    for c in casos:
        if op is not None and c.ops != frozenset({op}):
            continue
        if rapido and len(c.entrada) > (1 << 21):
            continue
        saida.append(c)
    return saida


def fuzz(ref, binario, segundos, op, tmp):
    """Lotes aleatorios ate o tempo esgotar. Retorna (ok, n_lotes, n_quadros)."""
    fim = time.time() + segundos
    lotes = quadros_total = 0
    semente = 0
    while time.time() < fim:
        semente += 1
        rng = random.Random(semente * 7919 + 13)
        teto = rng.choice((1 << 16, 1 << 20, gerar.MAX_PIXELS))
        ops = (op,) if op else gerar.OPS
        qs = gerar.lote_misto(rng, rng.randint(1, gerar.MAX_QUADROS), teto=teto,
                              ops=ops, alternado=rng.random() < 0.3)
        entrada = gerar.codificar(qs)
        msg = checar("fuzz#%d" % semente, entrada, ref, binario, tmp,
                     rng.random() < 0.5, rng)
        lotes += 1
        quadros_total += len(qs)
        if msg:
            caminho = os.path.join(tmp, "fuzz_semente_%d.bin" % semente)
            with open(caminho, "wb") as f:
                f.write(entrada)
            print("FALHA no fuzz (semente %d): %s" % (semente, msg))
            print("entrada salva em", caminho)
            return False, lotes, quadros_total
    return True, lotes, quadros_total


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--op", type=int, choices=gerar.OPS,
                    help="so uma operacao e os lotes dela")
    ap.add_argument("--bin", help="usa binario ja compilado (nao compila main.nim)")
    ap.add_argument("--rapido", action="store_true",
                    help="pula casos com entrada grande (> 2 MiB)")
    ap.add_argument("--aleatorio", type=float, metavar="SEGUNDOS",
                    help="fuzz com lotes aleatorios por SEGUNDOS apos a suite")
    args = ap.parse_args()

    tmp = tempfile.mkdtemp(prefix="rodar-")
    ok = False
    try:
        ok = executar_tudo(args, tmp)
    finally:
        if ok:
            shutil.rmtree(tmp, ignore_errors=True)
        else:
            print("temporarios mantidos em", tmp)
    return 0 if ok else 1


def executar_tudo(args, tmp):
    rng = random.Random(2024)
    print("[1/3] compilando referencia.nim")
    try:
        ref = compilar_referencia(tmp)
    except RuntimeError as e:
        print("ERRO", e)
        return False

    erros, n = validar_referencia(ref, args.op, tmp, rng)
    if erros:
        for e in erros:
            print("ERRO", e)
        return False
    print("      referencia == forca bruta em %d quadros minusculos: OK" % n)

    if args.bin:
        binario = os.path.abspath(args.bin)
        if not os.path.exists(binario):
            print("ERRO binario nao existe:", binario)
            return False
    else:
        if not os.path.exists(os.path.join(RAIZ, "main.nim")):
            print("main.nim nao existe em", RAIZ,
                  "- so a referencia foi validada (suite nao executada)")
            return True
        print("[2/3] compilando main.nim com o comando oficial")
        try:
            binario = compilar_main(tmp)
        except RuntimeError as e:
            print("ERRO", e)
            return False

    print("[3/3] suite de corretude")
    casos = filtrar(gerar.suite_correcao(), args.op, args.rapido)
    falhas = []
    total_q = total_px = 0
    for i, caso in enumerate(casos):
        pipe = i % 3 == 0
        quadros = gerar.dividir(caso.entrada) if caso.entrada else []
        total_q += len(quadros)
        total_px += sum(q.w * q.h for q in quadros)
        msg = checar(caso.nome, caso.entrada, ref, binario, tmp, pipe,
                     random.Random(i))
        modo = "pipe" if pipe else "arq."
        if msg:
            falhas.append(msg)
            print("FALHA [%s] %s" % (modo, msg))
        else:
            print("ok    [%s] %s (%d quadros)" % (modo, caso.nome, len(quadros)))
    print("suite: %d casos, %d quadros, %d pixels, %d falhas"
          % (len(casos), total_q, total_px, len(falhas)))

    ok = not falhas
    if args.aleatorio:
        passou, lotes, nq = fuzz(ref, binario, args.aleatorio, args.op, tmp)
        print("fuzz: %d lotes, %d quadros, %s"
              % (lotes, nq, "OK" if passou else "FALHA"))
        ok = ok and passou
    print("RESULTADO:", "OK" if ok else "FALHOU")
    return ok


if __name__ == "__main__":
    sys.exit(main())
