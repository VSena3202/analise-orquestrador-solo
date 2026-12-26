# Linha de varredura

Processador de lotes binários (stdin → stdout) para câmera monocromática, em Nim 1.6 e biblioteca padrão.

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
python3 tests/testar.py           # corretude, contra tests/referencia.nim
python3 tests/testar.py --medir   # Callgrind e Massif em lotes sintéticos próprios
```

## Convenções

- **Média (2):** janela recortada à imagem; empates exatos (`,5`) arredondam **para cima**: `(2·soma + n) div (2·n)`.
- **Contorno (3):** borda **replicada** (coordenadas limitadas à imagem), em todos os quadros. Um quadro 1×1 produz 0; em 1×N e N×1 só resta o gradiente ao longo do eixo existente.
- **Contraste (4):** mesma janela da média; `r = 0` produz 0.
- **Distância (5):** satura em 255; sem fontes, tudo é 255.
- Entrada truncada ou operação desconhecida (fora do contrato) encerra com código 1.

## Decisões de engenharia

- **AVX2.** Os intrínsecos vêm do cabeçalho do GCC (`immintrin.h`) via `importc`, sem C embutido, `emit` nem assembly. `-mavx2` e a ligação estática são pragmas do próprio código. **A CPU precisa ter AVX2**; não há caminho alternativo. O Valgrind 3.19 o suporta.
- **1 – Reconstrução:** frente de onda de 32 linhas, a linha *i* atrasada *i* colunas, de modo que filtros distintos rodam juntos em pistas de 8 bits. O Paeth é decidido sem truncamento pelas distâncias de C ao mínimo e ao máximo de {A, B}. O cálculo usa complementos, o que torna o piso de (A+B)/2 uma única instrução.
- **2 – Média:** somas horizontais por prefixo (módulo 2¹⁶), soma vertical deslizante e divisão por recíproco. Com área até 255 tudo cabe em 16 bits; acima disso, usa `float32`. A exatidão das duas divisões é verificada exaustivamente nos testes.
- **3 – Contorno:** `|Gx|+|Gy| = max(|Gx+Gy|, |Gx−Gy|)`, e os dois termos são diferenças de somas de blocos 2×2, reaproveitadas entre linhas.
- **4 – Contraste:** na horizontal, janelas sobrepostas de tamanho crescente; na vertical, van Herk/Gil-Werman. As margens são preenchidas temporariamente no buffer de entrada e restauradas.
- **5 – Distância:** passagem horizontal sobre blocos transpostos e duas verticais. Como 255 satura, bastam 254 linhas de antecipação, sem reter o quadro.
- **Memória:** buffers estáticos fixos (entrada 384 KiB, saída 1 MiB e rascunho de cerca de 1 MiB, mais folgas), sem alocação por quadro. A ligação estática evita mapear a libc dinâmica.

## Medidas locais

Lotes de `--medir`: quadros de 1024×1024, 640×480, 777×513 e 333×700; raios 2, 12 e 63 em 2 e 4. Os valores variam com as dimensões e os raios.

| Operação | Ir/pixel |
|---|---|
| 1 | 1.41 |
| 2 | 2.21 |
| 3 | 1.00 |
| 4 | 2.24 |
| 5 | 1.01 |

Pico no Massif (`--pages-as-heap=yes`): 3620864 bytes (3.45 MiB).
