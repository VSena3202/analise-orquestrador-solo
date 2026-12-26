# Linha de varredura

Processador de lotes binários em Nim 1.6.10. Lê quadros de stdin, escreve só os pixels em stdout.

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
python3 tests/testa.py /tmp/camera 150 1   # binário, rodadas, semente
python3 tests/mede.py /tmp/camera          # Callgrind + Massif em lotes sintéticos
```

`testa.py` compara byte a byte com `tests/referencia.py`: quadros degenerados, todos os raios, lotes mistos, pipes fragmentados, dimensões de 2048 e degraus que forçam os extremos da aritmética de 16 bits. Os lotes de `mede.py` são ilustrativos, não os do avaliador.

## Convenções

| Operação | Escolha |
|---|---|
| 2, empate | para cima: `piso((2S + n) / 2n)`, com `n` = pixels presentes |
| 3, borda | replicação do pixel de borda, também em imagens de 1 linha ou coluna (1x1 dá 0) |
| 2 e 4, janela | recortada à imagem; `r = 0` copia (2) ou dá zeros (4) |
| 1, primeira linha/coluna | vizinhos ausentes valem 0, inclusive no filtro 4 |
| Entrada truncada ou `op` inválida | código de saída diferente de zero |

## Algoritmos

- **1**: filtros 0, 1 e 2 são resolvidos por linha. Até 32 linhas de filtro 3 ou 4, mesmo não adjacentes, avançam juntas em frente de onda, uma faixa vetorial por linha. A média usa complementos, pois `avg` arredonda para cima.
- **2**: um anel guarda a soma horizontal de cada linha da janela. Nas linhas interiores mantém-se quociente e resto em 16 bits; a estimativa pode errar em uma unidade e o sinal do resto a corrige exatamente. Onde a contagem muda usa-se float, exato para somas abaixo de 2^22. O cabeçalho de `suavizacao.nim` traz os limites.
- **3**: `|Gx|+|Gy| = max(|Gx+Gy|, |Gx-Gy|)`, e ambos são diferenças entre somas de blocos 2x2 vizinhos.
- **4**: van Herk na vertical, duplicação de segmentos na horizontal. As amostras originais não são alteradas antes de saírem da janela.
- **5**: distância horizontal por linha, depois descida e subida. Como o resultado satura em 255, bastam nove blocos de 32 linhas em memória. A distância horizontal tem duas rotinas equivalentes, escolhidas pela densidade de zeros do bloco.

## Engenharia

- **SIMD**: AVX2 e BMI, por ligações `importc` aos intrínsecos do GCC (`src/simd.nim`), sem `emit` nem assembly. As opções do compilador estão em pragmas de `main.nim`. **Exige CPU com AVX2 e BMI; não há caminho alternativo.**
- **Memória**: nenhum quadro é guardado inteiro. Cada operação usa um `mmap` próprio, já zerado e liberado no fim do quadro, então não há resíduo entre quadros.
- **E/S**: `read`/`readv` direto nas linhas de trabalho e `write`/`writev` em lotes.
- **Sem inicialização da libc**: o executável é estático, tem `_start` próprio em Nim e da libc usa só `syscall`. Isso evita mapear cerca de 0,8 MiB. Em troca, o código não pode usar heap, exceções nem E/S padrão do Nim, e `memcpy`, `memset` etc. são definidos como nulos no ligador: uma chamada acidental falha na hora.
- **Tempo de compilação**: rotinas muito longas foram divididas em procs `inline`, porque a análise do Nim cresce mais que linearmente com o tamanho da rotina.
