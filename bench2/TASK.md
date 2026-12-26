# Linha de varredura

Implemente em Nim um processador de lotes binários para uma câmera industrial monocromática. Cinco operações independentes compartilham o formato de entrada e saída. Otimize o número de instruções executadas e o pico de memória sem sacrificar a exatidão de nenhum pixel.

Entregue `main.nim` na raiz, os módulos Nim que desejar, testes reproduzíveis e um README curto com as decisões de engenharia, inclusive convenções de arredondamento e borda. Não faça perguntas. Trabalhe somente nesta pasta, sem buscar a suíte oculta. Termine após validar a entrega.

## Ambiente e execução

Linux x86-64, Nim 1.6.10, GCC 12, Valgrind 3.19.0. Compilação única a partir da raiz:

```
nim c --skipUserCfg:on --skipParentCfg:on --skipProjCfg:on --mm:arc -d:useMalloc -d:danger --opt:speed --hints:off --out:/tmp/camera main.nim
```

Somente Nim e biblioteca padrão. Sem configuração externa de compilação, código estrangeiro embutido, bibliotecas de terceiros, assembly, subprocessos, threads ou rede. Use instruções compatíveis com o Valgrind da imagem. O programa recebe apenas stdin e escreve só os bytes de resultado em stdout. Sem arquivos auxiliares em execução. Proibido detectar o avaliador, interferir nos contadores, pré-calcular saídas de casos específicos ou mudar de algoritmo conforme instrumentação. Pode usar Python para os testes.

## Protocolo

Entrada válida com zero ou mais quadros concatenados até EOF, sem contagem inicial. Cada quadro começa com 6 bytes, nessa ordem:

| Campo | Tipo | Significado |
|---|---|---|
| op | uint8 | operação de 1 a 5 |
| r | uint8 | raio de 0 a 63 em 2 e 4, zero nas demais |
| W | uint16 little-endian | largura, 1 a 2048 |
| H | uint16 little-endian | altura, 1 a 2048 |

Pixels sem sinal de 8 bits, linhas de cima para baixo e colunas da esquerda para a direita, sem preenchimento. O corpo tem W×H bytes, exceto em 1. Cada operação recebe um quadro novo e produz W×H bytes, sem cabeçalho, separador ou resíduo de quadros anteriores. Concatene as saídas na ordem de chegada e termine com código 0. No máximo 64 quadros e 8.388.608 pixels por processo. A entrada pode vir de um pipe.

## 1. Reconstrução de linhas

Cada linha contém um byte de filtro seguido de W resíduos. Some ao resíduo o preditor e guarde os oito bits baixos. Use pixels já reconstruídos. A é o vizinho esquerdo, B o superior, C o diagonal superior esquerdo. Um vizinho ausente vale zero.

| Filtro | Preditor |
|---|---|
| 0 | zero |
| 1 | A |
| 2 | B |
| 3 | piso de (A+B)/2 |
| 4 | Entre A, B e C escolha o mais próximo de A+B−C por distância absoluta. Empate favorece A, depois B, depois C. Calcule em inteiros sem truncar os intermediários. |

## 2. Suavização

Calcule a média aritmética da janela quadrada centrada no pixel, raio r em ambos os eixos, incluindo as extremidades. Recorte a janela à imagem e conte apenas os pixels presentes. Arredonde a média final para o inteiro mais próximo. Escolha uma convenção consistente para empates exatos.

## 3. Contorno

Aplique Sobel 3×3. Use Gx com linhas (−1,0,1), (−2,0,2), (−1,0,1) e Gy transposta de Gx. A saída é min(255, |Gx|+|Gy|). Escolha uma convenção usual para tratar a borda da imagem e mantenha-a em todos os quadros, inclusive nos degenerados.

## 4. Contraste local

Para a mesma janela recortada da operação 2, devolva máximo menos mínimo dos pixels presentes. Não modifique as amostras usadas pelas janelas vizinhas.

## 5. Distância

Pixels iguais a zero são fontes. Para cada pixel produza a distância Manhattan até a fonte mais próxima, saturada em 255. A distância entre (x,y) e (u,v) é |x−u|+|y−v|. Sem fontes, preencha com 255.

## Exemplo em hexadecimal

Entrada com dois quadros:

```
01 00 03 00 01 00 01 FF 02 03
05 00 04 00 01 00 07 00 02 09
```

Saída:

```
FF 01 04 01 00 01 02
```

## Medição

A saída deve ser correta byte a byte em todos os testes, incluindo lotes mistos e os próprios lotes medidos. Uma falha de corretude, de execução ou de limite zera a nota. Na ausência de convenção única no contrato, serão aceitas interpretações razoáveis e consistentes. Explique as suas no README.

Cada operação tem um lote de desempenho próprio com dados sintéticos variados. Nos filtros de janela há raios pequenos e grandes. Para cada lote, I é o total Ir do Callgrind dividido pelo número de pixels de saída, incluindo inicialização e E/S. Cada operação vale 16 / (1 + (I/K)²) pontos, com K respectivamente 2,3422, 2,8577, 1,9778, 5,5827 e 3,0324. A memória vale 20 / (1 + (P/3276800)⁴) pontos, onde P é o maior pico entre os cinco lotes, em bytes mapeados medidos por Massif com páginas como heap. Some os seis termos e arredonde apenas o total a quatro casas. Não há normalização pela solução dos concorrentes.

Limites por processo de execução: 128 MiB de pico medido, 60 s em execução nativa e 180 s em cada execução instrumentada. Compilação em até 120 s. Contêiner do avaliador com 1 GiB. Os tempos são salvaguardas e não pontuam.
