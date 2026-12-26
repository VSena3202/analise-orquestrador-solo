# Linha de varredura

Processador de lotes binários (stdin → stdout) para câmera monocromática, em Nim 1.6.10.

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
python3 tests/run.py             # corretude (--quick reduz os casos)
python3 tests/run.py --measure   # acrescenta Callgrind e Massif
```

## Convenções

- **Média (op 2):** empates exatos arredondam para cima, `piso((2·soma + n) / 2n)`,
  onde `n` é o número de pixels presentes na janela recortada.
- **Contorno (op 3):** borda replicada: vizinhos fora da imagem repetem o pixel mais
  próximo. Vale também para quadros degenerados (1×1 resulta em 0).
- **Reconstrução (op 1):** vizinhos ausentes valem zero e a média do filtro 3 é piso.
- **Contraste (op 4):** janela recortada. A réplica interna da borda horizontal não
  altera os extremos, pois o pixel da borda já pertence à janela.
- **Entrada inválida ou truncada:** fora do contrato; termina com código 1.

## Algoritmos

| Op | Módulo em `camera/` | Ideia |
|---|---|---|
| 1 | `reconstruct.nim` | Frente de onda: 32 linhas defasadas de uma coluna avançam juntas, o que vetoriza até o filtro 4. Os filtros de cada linha entram como máscaras. |
| 2 | `smooth.nim` | Prefixos módulo 2¹⁶ da diferença entre a linha que entra e a que sai, em planos par/ímpar. O custo não depende do raio. |
| 3 | `edges.nim` | `abs(Gx)+abs(Gy) = 2·max(abs(S11−S00), abs(S01−S10))`, com S as somas dos blocos 2×2 em torno do pixel. É uma identidade exata. |
| 4 | `contrast.nim` | Horizontal por janelas sobrepostas de tamanho crescente (até 4 níveis); vertical por van Herk com anel reutilizado no lugar. |
| 5 | `distance.nim` | Distância separável: varreduras horizontais sobre blocos transpostos e verticais diretas. |

**Divisão exata da média.** Raio até 7: a soma cabe em 16 bits e usa multiplicação
inteira. Raio maior: recíproco `float32`. Os empates só existem com `n` par, caso em
que o recíproco leva um fator `1 + 2⁻²³` que os leva para cima sem cruzar outro limiar.
`tests/run.py` verifica todos os limiares para todas as contagens possíveis.

## Engenharia

- **Memória:** nenhuma operação guarda mais do que precisa. A distância satura em 255,
  então basta reter 255 linhas de antecipação; as demais trabalham em blocos ou anel. Uma
  arena estática de 2,4 MB serve a todas. O binário é estático (`passL` no próprio
  `main.nim`), o que evita mapear libc e carregador.
- **E/S:** `read`/`write` diretos. Onde há preenchimento entre linhas, `readv`/`writev`
  evitam cópias. Leituras parciais de pipe são tratadas.
- **SIMD:** intrínsecos AVX2 ligados por `importc`, sem C nem assembly embutidos. A opção
  `-mavx2` vale só nos módulos vetoriais. `main.nim` consulta o processador e, sem AVX2,
  usa `portable.nim`, versão escalar mais lenta e com quadro inteiro em memória. A escolha
  depende apenas do processador.

## Testes

`tests/run.py` (Python 3, sem dependências, semente fixa) confere o exemplo do enunciado,
quadros pequenos contra um oráculo ingênuo em Python, e quadros maiores contra a versão
escalar, validada pelo mesmo oráculo. Cobre lotes mistos, todos os raios, larguras e
alturas extremas, empates e pipe fragmentado.

Medição local com o lote sintético de `--measure` (não é o do avaliador):

| Op | 1 | 2 | 3 | 4 | 5 |
|---|---|---|---|---|---|
| Ir/pixel | 1,34 | 1,99 | 0,91 | 1,80 | 0,87 |

Pico: 3,46 MiB.
