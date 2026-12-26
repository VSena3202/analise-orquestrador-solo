# Processador de lotes para câmera monocromática

`main.nim` lê quadros de stdin até EOF e escreve os pixels em stdout. Há um módulo por operação em `src/`.

```
./build.sh                               # mesma linha de compilação do contrato, gera /tmp/camera
python3 tests/test_camera.py             # exemplo, degenerados, todos os raios, lotes mistos, pipes lentos
python3 tests/check_division.py          # prova por enumeração da divisão inteira da operação 2
python3 tests/test_wide.py               # quadros largos e carga máxima (demora alguns minutos)
python3 tests/bench.py                   # Ir por pixel e pico de memória em lotes sintéticos próprios
```

`test_camera.py [binário] [semente] [rodadas]` compara com `tests/reference.py`, escrita direto do contrato.

## Convenções

- **Suavização:** empates exatos sobem, ou seja, `floor(soma/n + 1/2)`, com `n` igual à contagem da janela recortada.
- **Contorno:** borda replicada, com cada coordenada limitada à imagem. Vale também em quadros de uma linha ou coluna: 1×1 dá 0, e 1×N ou N×1 dão só o gradiente que existe.
- **Contraste local e suavização:** janela recortada; raio 0 dá zero e identidade, respectivamente.
- **Distância:** satura em 255; sem fontes, tudo 255.
- **Reconstrução:** "Average" usa piso e "Paeth" desempata em A, B, C.
- Entrada truncada ou inválida, fora do contrato, encerra com código 1.

## Decisões gerais

- **AVX2** por intrínsecos do próprio GCC, declarados em `src/simd.nim`. O Valgrind 3.19 os executa. O processador precisa ter AVX2; não há caminho alternativo.
- **Ligação estática**, pedida por pragma em `main.nim`: evita mapear libc e carregador, e derruba o pico de base de 4,1 MB para cerca de 0,9 MB.
- **Fluxo:** nenhum quadro é guardado inteiro. As linhas vão por `readv`/`writev` direto aos vetores de trabalho. Os auxiliares cabem nos 132 KiB de heap que a libc já reserva.
- Vários vetores têm passo fixo em tempo de compilação, para que o GCC os enderece com um só registrador.

## Operações

1. **Reconstrução.** Filtros 0, 1 e 2 são resolvidos por linha. Até 32 linhas dos filtros 3 e 4 andam juntas em diagonal: a faixa `i` trata a coluna `t-i`, e seu vizinho superior é o resultado da faixa `i-1` no passo anterior. Linhas de filtro 2 entre elas viram um deslocamento somado a B. Paeth é reescrito com mínimo, máximo e subtração saturada, sem sair de 8 bits.
2. **Suavização.** Um anel guarda as somas horizontais das linhas da janela, e só a diferença entre a que entra e a que sai é aplicada.
   - Até r = 7 a soma cabe em 16 bits e a divisão é um produto por recíproco exato (n = 196 precisa de uma variante, tratada no código).
   - A partir de r = 8 guardam-se quociente e resto. A variação do quociente é estimada por recíproco, com erro 0 ou −1, e corrigida pelo resto exato. Não há acúmulo de erro.
3. **Contorno.** Com Q igual à soma de um bloco 2×2, a saída é `2·max(|ΔQ| nas duas diagonais)`. Cada Q serve a duas linhas.
4. **Contraste.** Na horizontal, janelas crescentes por sobreposição. Na vertical, van Herk/Gil-Werman, com custo independente do raio. A replicação da borda é só interna e equivale ao recorte, porque o pixel repetido já pertence à janela.
5. **Distância.** Blocos de 32 linhas são transpostos, varridos nos dois sentidos, e a vertical é uma passada para baixo e outra para cima. Um bloco sai assim que nenhuma linha futura pode alterá-lo, no máximo 255 linhas depois. Os blocos pendentes ocupam memória sob demanda.

O algoritmo depende apenas de operação, raio, dimensões e dados do quadro.
