# Linha de varredura

Processador de lotes de quadros de 8 bits, stdin → stdout, em Nim 1.6.10.

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
python3 tests/run_tests.py            # correção (compila e usa tests/reference.nim)
python3 tests/bench.py /tmp/camera    # Ir/pixel e pico de páginas; 2º argumento filtra operações
```

## Convenções

- **Suavização:** média arredondada ao inteiro mais próximo, **empate para cima**
  (`(2S + n) div 2n`). Janela recortada, só pixels presentes contam.
- **Contorno:** **borda replicada** (o vizinho de fora repete o pixel da borda), em todos os
  quadros. Imagem de 1 linha ou coluna tem gradiente nulo nesse eixo.
- **Contraste:** janela recortada; r = 0 devolve zeros.
- **Distância:** sem fontes, tudo 255.
- Quadro truncado, operação desconhecida ou erro de E/S: código 1. O raio é ignorado em 1, 3 e 5.

## Decisões

- **Fluxo:** nenhum quadro inteiro fica na memória. `readv`/`writev` leem e gravam direto nas
  linhas de um anel com folgas, sem cópia intermediária.
- **1 · linhas:** filtros 0, 1 e 2 são vetoriais dentro da linha. 3 e 4 são seriais, então 32
  linhas andam em paralelo, transpostas. Um escalonador junta linhas independentes ou encadeadas
  (cada uma um pixel atrás da anterior) e escolhe o lote mais barato por linha. Guardar o
  complemento faz de `piso((A+B)/2)` uma única instrução.
- **2 · média:** soma horizontal por somas de 4 pixels (r ≤ 7) ou prefixos módulo 2¹⁶, depois soma
  vertical corrente. A divisão é exata: multiplicação inteira para r ≤ 7; acima, um `float32` cujo
  resultado é um subnormal com os bits do quociente já arredondado. `tests/test_division.nim`
  verifica todas as contagens possíveis em todas as fronteiras de arredondamento.
- **3 · Sobel:** `|Gx|+|Gy| = 2·max(|p|,|q|)`, com p e q diferenças de somas de blocos 2×2.
- **4 · contraste:** vertical por união direta (r ≤ 4) ou van Herk/Gil-Werman; horizontal por
  janelas que quadruplicam. As amostras originais só são sobrescritas quando já não são usadas.
- **5 · distância:** descida e subida por linha; só linhas com fontes propagam na horizontal, por
  cones locais (fontes esparsas) ou passadas de passo 1, 2, 4… (densas). O anel de 254 linhas mais
  um lote basta porque a saída satura em 255.
- **Partida:** `src/start.nim` define `_start` e usa só a função `syscall` da libc. Evita mapear
  cerca de 1 MiB de libc e heap; em troca, módulos não podem ter inicialização global.

A escolha de algoritmo depende apenas de dados, raio e dimensões.

## Requisitos e limites

Exige CPU x86-64 com **AVX2, FMA e BMI**, sem alternativa escalar; o Valgrind 3.19 emula todas. As
instruções vêm por `importc` dos intrínsecos do GCC, e as opções de compilação estão em pragmas nos
próprios módulos. A ligação é estática e requer `libc.a` (pacote `libc6-dev`).

## Medidas

Quadros de 1024×768; pico para 2048×1024 com r = 63. Dados sintéticos de `tests/bench.py`.

| Operação | Ir/pixel | Pico (bytes) |
|---|---|---|
| 1 | 0,67 (filtros cíclicos), 0,79 (aleatórios), 1,45 (só 2, 3 e 4) | 806.912 |
| 2 | 0,94 (r=1) · 1,36 (r=7) · 1,75 (r=31) · 1,85 (r=63) | 819.200 |
| 3 | 0,73 | 266.240 |
| 4 | 0,74 (r=1) · 1,71 (r=15) · 2,20 (r=63) | 811.008 |
| 5 | 0,47 (sem fontes) a 1,11 (metade fontes) | 933.888 |
