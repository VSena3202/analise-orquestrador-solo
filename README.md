# Benchmark 2 · Processamento de imagens em Nim

Quanto custa delegar uma tarefa de otimização de baixo nível e como isso afeta a eficiência do programa entregue? O Claude Code executa a [mesma tarefa](bench2/TASK.md) em três condições. O Opus 5.6 trabalha sozinho em A, gerencia Sonnet e Haiku em B e decide se delega em C.

O [protocolo](agent.md) define a validação por pixel, a medição de instruções e pico de memória, o isolamento e os critérios de comparação. O novo piloto segue a ordem A1, B1, C1 com até 90 minutos e US$ 15 por rodada. Qualquer bloco seguinte depende de autorização.

## Reprodução local do avaliador

A partir de `bench2/`, com Docker Linux amd64 e o binário local do Claude Code descrito em `docker/build.sh`, use os comandos abaixo. O avaliador funciona sem token. Os artefatos de execução ficam fora do Git.

```bash
docker/build.sh
sha256sum -c freeze.sha256
mkdir -p results
for i in 1 2 3; do
  judge/score.sh judge/reference > "results/final-ref$i.json"
done
cmp results/final-ref1.json results/final-ref2.json
cmp results/final-ref1.json results/final-ref3.json
python3 -B judge/mutants.py
```

A tag local `benchmark-2` preserva o enunciado anterior de gestão de produção. O primeiro piloto ficou fora da comparação atual. A pasta `bench/` pertence ao experimento anterior ao Benchmark 2.
