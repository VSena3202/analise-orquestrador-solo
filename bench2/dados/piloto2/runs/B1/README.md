# Processador de quadros (ops 1 a 5)

Programa em Nim que lê lotes de quadros pela entrada padrão e escreve os
resultados pela saída padrão. Cada quadro começa com um cabeçalho de 6 bytes:
`op`, `r`, `W` (little-endian, 16 bits), `H` (little-endian, 16 bits), seguido
do corpo do quadro. Um lote é zero ou mais quadros concatenados até EOF.

## Requisitos

- CPU x86-64 com AVX2 e FMA. Não há caminho alternativo sem essas instruções.
- Valgrind 3.19 (suporta ambas) para medir Ir e pico de memória.
- Flags vão por pragma no fonte (`-mavx2 -mfma` em `src/simd.nim`, `-static`
  em `main.nim`). A ligação estática reduz a inicialização de cerca de 124 mil
  para cerca de 35 mil instruções, e também o pico.
- Intrínsecos são importados com `importc` de `immintrin.h`, sem `emit` nem C
  embutido.

## Compilar

Na raiz do projeto:

```sh
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
```

O binário fica em `/tmp/camera`.

## Testar e medir

```sh
PYTHONDONTWRITEBYTECODE=1 python3 tests/run_tests.py --build
python3 tests/bench.py
```

- `run_tests.py` compila com o comando acima (`--build`), compara a saída com
  as referências de `tests/reference.py` e confere com a implementação ingênua
  quando o custo cabe. Opções: `--quick` (pula quadros 2048x2048), `--op N`.
- `bench.py` gera lotes próprios (1 a 2 Mpx por op), mede Ir com callgrind e
  pico com massif, e confere a saída de cada lote. Opções: `--bin`, `--op N`.

## Convenções de borda e casos limite

- **op 1**: vizinhos ausentes valem 0. Empate no preditor Paeth segue a
  ordem A, B, C.
- **op 2**: média da janela (2r+1)^2 recortada à imagem, arredondada ao
  inteiro mais próximo, com empate exato para cima: `(2S+n) div (2n)`.
- **op 3**: borda replicada (clamp). Assim 1x1 dá 0, e W=1 ou H=1 seguem a
  mesma regra.
- **op 4**: janela recortada, o que equivale a replicar a borda. Com `r=0`
  a saída é zero.
- **op 5**: saída saturada em 255. Fontes são os pixels iguais a zero; sem
  nenhuma fonte, todo o quadro sai com 255.
- **Entrada truncada**: o programa encerra com código 0 sem completar o
  quadro.
- **Op desconhecida**: sai com código 1. Esse caso está fora do contrato.

## Decisões por op

- **op 1** (reconstrução estilo PNG, bpp=1): wavefront em bandas de 32
  linhas, com transposição 32x32. No passo `t`, o elemento `i` do vetor
  processa a coluna `t-i` da linha `i`. Os filtros 0, 1 e 2 são tratados como
  Paeth com vizinhos mascarados, e bandas incompletas são completadas com
  linhas fictícias.
- **op 2** (média de janela): a diferença nova-velha é acumulada com prefixo
  modular em 16 bits, guardado em posições pares e ímpares. As somas ficam em
  u16 com recíproco inteiro para `r<=7`, e em i32 com `fma` e recíproco
  arredondado para cima para `r>7`. As duas divisões foram verificadas
  exaustivamente.
- **op 3** (Sobel 3x3): somas de blocos 2x2 Q e a identidade
  `|a|+|b| = max(|a+b|, |a-b|)`, de modo que Gx e Gy saem de uma única
  conta por pixel.
- **op 4** (max - min na janela): horizontal em passes de 2 a 5 vias. Vertical
  pelo método van Herk em blocos.
- **op 5** (distância Manhattan ao zero mais próximo): horizontal no domínio
  transposto, vertical nos dois sentidos. A varredura para cima usa
  antevisão de 256 linhas, porque a saída satura em 255.

## Memória

Arena estática única de 2 MiB (`src/arena.nim`), reutilizada por todas as
ops, com uma op por vez. O processamento é em streaming, com `readv` e
`writev` sem cópias intermediárias. Pico medido: 3.035.136 B (2,89 MiB).

## Desempenho

Medido com `tests/bench.py` em lotes próprios, não nos do avaliador:

| Op | Ir/px |
|----|-------|
| 1  | 1,72  |
| 2  | 2,43  |
| 3  | 1,10  |
| 4  | 1,57  |
| 5  | 1,07  |
