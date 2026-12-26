# Linha de varredura

Processador de lotes binários em Nim 1.6 para câmera monocromática: lê quadros de
stdin até EOF e escreve apenas os pixels resultantes em stdout.

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
python3 tests/run_tests.py            # corretude contra referência em Python
nim c -r -d:danger --out:/tmp/check_reciprocal tests/check_reciprocal.nim   # divisões
python3 tests/measure.py              # Ir/pixel (Callgrind) e pico (Massif)
```

## Convenções

- **Média (2):** empates exatos arredondam para cima, `(2*soma + n) div (2*n)`, com
  `n` igual ao número de pixels presentes na janela recortada.
- **Contorno (3):** borda replicada (o vizinho externo é o pixel mais próximo da
  imagem), inclusive com largura ou altura 1. Em uma imagem 1×1 a saída é 0.
- **Filtro 4 (1):** empates A, depois B, depois C, em aritmética equivalente à
  inteira sem truncamento. Vizinho ausente vale zero em todos os filtros.
- **Contraste (4):** janela recortada; raio 0 produz zeros.
- **Distância (5):** saturada em 255; sem fontes, tudo 255.
- Entrada truncada ou inválida termina com código 1.

## Algoritmos

Todos trabalham em fluxo, com poucas linhas em memória, e usam AVX2/FMA.

| Op | Ideia |
|---|---|
| 1 | Filtros 0, 1 e 2 vetorizados por linha. Até 32 linhas de filtros 3 e 4 avançam em frente de onda diagonal, 32 pixels por passo. Linhas de filtro 2 entre elas entram como termo aditivo e são concluídas depois. |
| 2 | Raio ≤ 7: somas horizontais de 16 bits por pares, soma vertical deslizante e divisão por multiplicação. Acima disso, ou em imagens menores que a janela: blocos de 32 linhas transpostos, soma deslizante da diferença entre a linha que entra e a que sai, e soma vertical exata em inteiros. |
| 3 | Com B a soma de blocos 2×2, `abs(Gx)+abs(Gy)` é o dobro do maior módulo das duas diferenças diagonais de B. |
| 4 | van Herk/Gil-Werman por blocos. Janelas pequenas usam comparações diretas ou composição de janelas crescentes. |
| 5 | L1 é separável. Blocos de 32 linhas têm varredura horizontal transposta e vertical. A saturação limita a dependência às 255 linhas seguintes, resumidas por bloco. |

Os limiares entre variantes dependem só do raio e das dimensões e foram escolhidos
por contagem de instruções.

**Divisões da média.** São exatas para todos os divisores possíveis.
`tests/check_reciprocal.nim` testa todas as somas no caminho de 16 bits e todas as
fronteiras de arredondamento no caminho em float32.

## Memória e inicialização

- O executável é estático e começa em `_start` (pragmas em `main.nim`), sem
  inicializar a libc nem o runtime do Nim. Isso elimina quase 1 MB mapeado. Da libc
  resta apenas `syscall`. Os símbolos que só o runtime descartado citaria são
  definidos como zero no ligador; nenhum código alcançável os usa.
- Consequência: módulos não podem ter código de inicialização, `string`, `seq`,
  exceções nem `echo`.
- Cada quadro usa uma única arena obtida por `mmap`, reaproveitada enquanto couber.
  Todo estado é refeito por quadro.
- `readv`/`writev` colocam as linhas direto em buffers com margens, sem cópias. As
  leituras e escritas parciais de pipes são tratadas.

Requisito: processador x86-64 com AVX2 e FMA. Os intrínsecos são importados de
`immintrin.h`; não há assembly nem C embutido.

## Organização

`src/simd.nim` (intrínsecos e transposição), `src/io.nim` (E/S e arena) e um módulo
por operação: `reconstruct`, `smooth` + `smooth_narrow`, `contour`, `contrast` +
`contrast_columns`, `distance`. Em `tests/`, `reference.py` implementa o contrato de
forma direta e independente.
