# Processador de lotes da câmera

`main.nim` lê o lote de stdin e escreve os pixels em stdout. Compilação: o comando
único do enunciado, na raiz. Há um arquivo por operação (`unfilter`, `blur`, `sobel`,
`contrast`, `distance`), mais `simd` (intrínsecos), `vecutil` (transposição, cópia),
`cameraio` (E/S, memória) e `scalar` (caminho sem vetores).

## Convenções

| Ponto | Escolha |
|---|---|
| Op. 2, empate exato | meio para cima: `piso((2S+n)/(2n))`, com `n` = pixels presentes |
| Op. 3, borda | replica o pixel mais próximo, em todos os quadros. Com W=1 vale Gx=0; com H=1, Gy=0 |
| Op. 1, filtro 4 | empate favorece A, B, C, em inteiros |
| Op. 5, sem fontes | tudo 255; somas saturadas em 255, sem dar a volta |
| Raio 0 | op. 2 copia o quadro, op. 4 devolve zeros |
| Entrada truncada | código 1 (o contrato garante entrada válida) |

## Decisões

- **AVX2 com alternativa.** Os núcleos usam intrínsecos do compilador importados pela FFI
  do Nim, sem C embutido nem assembly, e só esses procedimentos são compilados para AVX2.
  A CPU é consultada no início: sem AVX2, ou com W < 128, roda `scalar.nim`. A escolha
  depende apenas da CPU e da largura.
- **Op. 1.** Linhas independentes saem direto. Média e Paeth correm em frente de onda, 32
  linhas em paralelo com um pixel de defasagem, sobre ladrilhos transpostos.
- **Op. 2.** Somas em 16 bits, pares e ímpares separados. Raio até 7: soma direta das colunas.
  Acima disso guarda quociente e resto por coluna e aplica só a diferença entre a linha que
  entra e a que sai. A divisão por multiplicação é exata (`tests/check_division.py` percorre
  todos os divisores). Saltos que não cabem em 16 bits são detectados e a linha é refeita
  com inteiros largos.
- **Op. 3.** `|Gx|+|Gy|` é o dobro do maior módulo entre duas diferenças diagonais de somas 2×2.
- **Op. 4.** Horizontal por janelas sobrepostas crescentes, vertical por blocos de van Herk.
  As amostras nunca são alteradas para as janelas vizinhas.
- **Op. 5.** Uma descida com propagação horizontal e uma subida. O modo de propagação
  (por fonte, por passos dobrados ou em ladrilho transposto) segue o custo das linhas
  anteriores. Só ficam na memória as linhas que uma fonte ainda não lida pode melhorar.
- **Memória.** Tudo é processado em fluxo, com uma arena única via `mmap`. O binário é
  estático (`passL` em `main.nim`), o que evita mapear libc, libm e carregador, e o heap
  ocioso da inicialização é devolvido ao sistema.

## Testes

```
python3 tests/run.py                 # corretude, cerca de 2 min
python3 tests/run.py --only-measure  # Ir por pixel e pico (Valgrind); --detail por quadro
python3 tests/check_division.py
```

A corretude compara o programa com uma referência ingênua em Python e com a versão escalar
(`-d:forceScalar`) em todos os raios, larguras de fronteira, quadros 2048×2048, lote misto de
64 quadros e pipe fragmentado. As sementes são fixas.

Com os lotes sintéticos de `tests/run.py`, que não são os do avaliador:

| Operação | Ir/pixel | Pico (bytes) |
|---|---|---|
| 1 | 1,2108 | 1011712 |
| 2 | 1,7306 | 1069056 |
| 3 | 0,8404 | 966656 |
| 4 | 2,0007 | 1208320 |
| 5 | 0,9931 | 1314816 |
