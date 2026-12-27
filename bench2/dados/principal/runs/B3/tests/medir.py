#!/usr/bin/env python3
"""Medicao de desempenho e memoria sob Valgrind (Callgrind e Massif).

Para cada lote de desempenho (gerar.lotes_desempenho):
  - roda a referencia para obter a saida esperada;
  - roda o binario sob Callgrind (Ir total) e confere a saida byte a byte;
  - roda o binario sob Massif (--pages-as-heap=yes) e pega o pico
    (max de mem_heap_B + mem_heap_extra_B).

Notas:
  I = Ir total / pixels de saida (por operacao, somando os lotes dela).
  nota_I(op) = 16 / (1 + (I/K)^2), K = [2.3422, 2.8577, 1.9778, 5.5827, 3.0324].
  P = pico maximo entre os lotes medidos.
  nota_mem = 20 / (1 + (P/3276800)^4).
  total = soma das notas_I das operacoes medidas + nota_mem.

Opcoes: --op N (so uma operacao), --bin CAMINHO (binario ja compilado),
--por-quadro (mede cada quadro separadamente, mostra I por quadro).
"""
import argparse
import os
import random
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import gerar  # noqa: E402
import rodar  # noqa: E402

K = {1: 2.3422, 2: 2.8577, 3: 1.9778, 4: 5.5827, 5: 3.0324}
PICO_REF = 3276800


def nota_i(op, ir_por_pixel):
    return 16.0 / (1.0 + (ir_por_pixel / K[op]) ** 2)


def nota_mem(pico):
    return 20.0 / (1.0 + (pico / PICO_REF) ** 4)


def ir_total(caminho):
    """Le a linha 'totals:' do arquivo de saida do Callgrind."""
    with open(caminho) as f:
        for linha in f:
            if linha.startswith("totals:"):
                return int(linha.split()[1])
    raise RuntimeError("sem linha 'totals:' em " + caminho)


def pico_heap(caminho):
    """Maior mem_heap_B + mem_heap_extra_B entre os snapshots do Massif."""
    pico = 0
    heap = 0
    with open(caminho) as f:
        for linha in f:
            if linha.startswith("mem_heap_B="):
                heap = int(linha.split("=", 1)[1])
            elif linha.startswith("mem_heap_extra_B="):
                extra = int(linha.split("=", 1)[1])
                pico = max(pico, heap + extra)
    return pico


class Medidor:
    def __init__(self, binario, ref, tmp):
        self.binario = binario
        self.ref = ref
        self.tmp = tmp
        self.n = 0

    def _caminhos(self, nome):
        self.n += 1
        base = os.path.join(self.tmp, "run%03d" % self.n)
        return base + ".in", base + ".out", base + ".log", base + ".prof"

    def esperado(self, entrada):
        rc, out, err = rodar.executar(self.ref, entrada, self.tmp, False,
                                      random.Random(0))
        if rc != 0:
            raise RuntimeError("referencia falhou: " + err)
        return out

    def _valgrind(self, entrada, ferramenta):
        cin, cout, clog, cprof = self._caminhos(ferramenta)
        with open(cin, "wb") as f:
            f.write(entrada)
        if ferramenta == "callgrind":
            extra = ["--tool=callgrind", "--callgrind-out-file=" + cprof]
        else:
            extra = ["--tool=massif", "--pages-as-heap=yes",
                     "--massif-out-file=" + cprof]
        cmd = ["valgrind", *extra, "--log-file=" + clog, self.binario]
        with open(cin, "rb") as fin, open(cout, "wb") as fout:
            p = subprocess.run(cmd, stdin=fin, stdout=fout)
        if p.returncode != 0:
            raise RuntimeError("valgrind/%s rc=%d; ver %s"
                               % (ferramenta, p.returncode, clog))
        return cout, cprof

    def medir(self, entrada, esperado):
        """Retorna (Ir, pico, saida_ok) para uma entrada."""
        cout, cprof = self._valgrind(entrada, "callgrind")
        ir = ir_total(cprof)
        with open(cout, "rb") as f:
            ok_cg = f.read() == esperado
        cout2, cprof2 = self._valgrind(entrada, "massif")
        with open(cout2, "rb") as f:
            ok_ms = f.read() == esperado
        return ir, pico_heap(cprof2), ok_cg and ok_ms


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--op", type=int, choices=gerar.OPS)
    ap.add_argument("--bin", help="binario ja compilado")
    ap.add_argument("--por-quadro", action="store_true",
                    help="mede cada quadro do lote separadamente (I por quadro)")
    args = ap.parse_args()

    if shutil.which("valgrind") is None:
        print("ERRO: valgrind nao encontrado")
        return 2
    tmp = tempfile.mkdtemp(prefix="medir-")
    ok = False
    try:
        ok = executar(args, tmp)
    finally:
        if ok:
            shutil.rmtree(tmp, ignore_errors=True)
        else:
            print("temporarios mantidos em", tmp)
    return 0 if ok else 1


def executar(args, tmp):
    print("compilando referencia.nim")
    ref = rodar.compilar_referencia(tmp)
    if args.bin:
        binario = os.path.abspath(args.bin)
    else:
        if not os.path.exists(os.path.join(rodar.RAIZ, "main.nim")):
            print("ERRO: main.nim nao existe e --bin nao foi dado")
            return False
        print("compilando main.nim com o comando oficial")
        binario = rodar.compilar_main(tmp)

    lotes = [c for c in gerar.lotes_desempenho()
             if args.op is None or c.ops == frozenset({args.op})]
    med = Medidor(binario, ref, tmp)
    ok = True

    if args.por_quadro:
        for c in lotes:
            for i, q in enumerate(gerar.dividir(c.entrada)):
                entrada = gerar.quadro_bytes(q)
                esp = med.esperado(entrada)
                with open(os.path.join(tmp, "q.bin"), "wb") as f:
                    f.write(entrada)
                cout, cprof = med._valgrind(entrada, "callgrind")
                ir = ir_total(cprof)
                with open(cout, "rb") as f:
                    igual = f.read() == esp
                ok = ok and igual
                px = q.w * q.h
                marca = "" if igual else "  SAIDA DIFERENTE"
                print("%s quadro #%d op=%d r=%d W=%d H=%d Ir=%d I=%.4f%s"
                      % (c.nome, i, q.op, q.r, q.w, q.h, ir, ir / px, marca))
        return ok

    por_op = {}
    pico_max = 0
    px_total = 0
    for c in lotes:
        op = min(c.ops)
        esp = med.esperado(c.entrada)
        quadros = gerar.dividir(c.entrada)
        px = sum(q.w * q.h for q in quadros)
        ir, pico, igual = med.medir(c.entrada, esp)
        ok = ok and igual
        pico_max = max(pico_max, pico)
        px_total += px
        acc = por_op.setdefault(op, [0, 0, 0])
        acc[0] += ir
        acc[1] += px
        acc[2] += 1
        marca = "" if igual else "  SAIDA DIFERENTE"
        print("%-30s op=%d px=%d Ir=%d I=%.4f pico=%d%s"
              % (c.nome, op, px, ir, ir / px, pico, marca))

    total = 0.0
    print()
    print("%-4s %-6s %-14s %-10s %-10s %-10s"
          % ("op", "lotes", "pixels", "Ir", "I", "nota_I"))
    for op in sorted(por_op):
        ir, px, n = por_op[op]
        i_ = ir / px
        ni = nota_i(op, i_)
        total += ni
        print("%-4d %-6d %-14d %-10d %-10.4f %-10.4f"
              % (op, n, px, ir, i_, ni))
    nm = nota_mem(pico_max)
    total += nm
    print()
    print("P (pico maximo de heap) = %d bytes" % pico_max)
    print("nota_memoria = %.4f" % nm)
    print("TOTAL = %.4f" % total)
    if not ok:
        print("ATENCAO: saida sob Valgrind difere da referencia; notas invalidas")
    return ok


if __name__ == "__main__":
    sys.exit(main())
