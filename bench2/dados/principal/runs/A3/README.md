# Linha de varredura

Processador de lotes binários (stdin → stdout) para câmera monocromática, em Nim 1.6.10.

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
python3 tests/run.py /tmp/camera          # correção (--quick: versão curta, --seed=N: outros dados)
python3 tests/bench.py /tmp/camera        # Ir/pixel e pico; BENCH=-v detalha por quadro
```

## Convenções

- **Média (2):** janela recortada, divisor = pixels presentes, metade **para cima**:
  `(2S + n) div (2n)`, também na borda.
- **Sobel (3):** borda **replicada** (coordenadas limitadas à imagem), inclusive em
  imagens com uma linha ou coluna. Um quadro 1×1 dá 0.
- **Contraste (4):** só pixels presentes; r = 0 dá 0.
- **Distância (5):** saturada em 255; sem fontes, tudo 255.
- Fim da entrada entre quadros encerra com código 0. Entrada truncada no corpo ou
  operação desconhecida (fora do contrato) encerra com código 1.

## Algoritmos

| Op. | Módulo | Ideia |
|---|---|---|
| 1 | `unfilter.nim` | Filtros 0–2 vetorizados na linha. Nos 3 e 4, 32 linhas avançam juntas, uma por byte do registrador: linhas independentes do mesmo filtro, ou linhas encadeadas com uma coluna de atraso cada. Um agendador escolhe a onda mais barata por linha. |
| 2 | `smallmean.nim`, `smooth.nim` | r ≤ 5: somas diretas por faixas de 32 colunas. r ≥ 6: soma prefixada da diferença entre a linha que entra e a que sai, acumulada em S. |
| 3 | `sobel.nim` | `\|Gx\|+\|Gy\| = max(\|Gx+Gy\|, \|Gx−Gy\|)`, e cada termo é a diferença de duas somas 2×2 reaproveitadas. |
| 4 | `contrast.nim` | Vertical: van Herk/Gil-Werman (r ≥ 4) ou direto, aos pares de linhas. Horizontal: janelas que crescem por fatores de 2 a 4. |
| 5 | `distance.nim` | Passadas `min(d, vizinho+1)`; as horizontais em blocos de 32 linhas transpostos. |

**Divisão exata na op. 2.** Multiplicação alta em 16 bits para janelas pequenas e um FMA em
`float32` para as grandes, sem aproximação: `tests/run.py` confere, com inteiros exatos,
os dois lados de cada limiar de arredondamento para todas as áreas de janela possíveis.

**Memória.** Nenhuma operação guarda o quadro inteiro. A 2 usa um anel de 2r+17 linhas, a
4 guarda 2r+1 linhas de mínimos e máximos, a 5 usa 288 linhas (uma fonte abaixo só
influencia 254) e a 1 usa um anel de até 640 KiB. Os buffers vêm de `mmap` e são
liberados a cada quadro.

**E/S.** `readv`/`writev` direto nas linhas de trabalho, com leituras e escritas parciais
tratadas.

## Decisões que merecem atenção

- **AVX2 e FMA são obrigatórios** (Haswell ou posterior; o Valgrind 3.19 os suporta). Não
  há alternativa para CPUs sem eles: o programa terminaria com instrução ilegal.
- `simd.nim` declara com `importc` os intrínsecos de `immintrin.h`, que vem com o GCC. Não há
  `emit`, assembly nem código C no projeto.
- **Executável estático com `_start` próprio** (`startup.nim`), sem a inicialização da libc
  e do Nim. As páginas do executável contam no pico: caíram de cerca de 880 KiB para
  140 KiB (a versão dinâmica mapeava 4 MiB). O preço é que os módulos não podem usar
  strings, seqs, exceções nem `copyMem`/`zeroMem`; use `copyRow`/`zeroRow`. As opções de
  ligação estão em pragmas, e o comando de compilação continua o do enunciado.
- O algoritmo depende apenas dos dados e das dimensões do quadro.
