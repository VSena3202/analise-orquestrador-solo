# Validação do reinício em Nim

Imagem linux/amd64 bench2-nim `sha256:92ded9cb30a819e8a3ee48647e5906b2cb36aecb07b1d410bb1b17d838f09709`. Claude Code 2.1.353, Nim 1.6.10, GCC 12.2.0 e Valgrind 3.19.0. Mantidos compilação, oráculo Python, cargas e limites do piloto 2. Entrada por pipe nos 42 lotes nativos e arquivo regular nas duas medições de cada operação para evitar leituras parciais variáveis.

## Calibração

S é o Ir por pixel da referência escalar original. V vem de outra implementação Nim com ligação estática e autovetorização AVX2. O diagnóstico GCC `-fopt-info-vec-optimized` confirmou laços com vetores de 32 bytes no módulo principal. Algumas dependências continuam escalares. No desenvolvimento desse controle, a varredura de cada deslocamento do contraste deu lugar a expansões sucessivas da janela. Os dois controles são independentes das entregas e passaram em todos os lotes, com 726.955 pixels por operação medida.

| Operação | Ir escalar | Ir autovetorizado | K |
|---|---:|---:|---:|
| Reconstrução | 22.328.315 | 7.390.139 | 2,3422 |
| Média | 33.238.303 | 27.061.705 | 2,8577 |
| Sobel | 271.912.219 | 3.980.181 | 1,9778 |
| Contraste | 126.855.155 | 110.809.705 | 5,5827 |
| Distância | 37.428.242 | 13.489.334 | 3,0324 |

Os controles simples ainda gastam muitas instruções frente a soluções especializadas. Defini metas T = mínimo(S/16, V/4). Os fatores são escolhas de projeto inspiradas em 16 elementos de 16 bits por vetor AVX2 e em uma redução adicional de quatro vezes sobre laços parcialmente vetorizados. Não são acelerações medidas nem limites físicos. Para atenuar extremos ligados ao algoritmo de um controle, K é a média geométrica de T com a mediana dos cinco T, fixada em quatro casas. O pico vetorizado de 3.276.800 bytes define o centro da memória. A escalar atingiu 6.647.808 bytes.

Instruções dão 8 de 16 pontos em K e 12,8 em K/2. A memória dá 10 de 20 no centro e decresce estritamente para P positivo. O expoente 4 amplia a sensibilidade a pequenas diferenças relativas no espaço mapeado, que inclui custos fixos. O expoente 2 nas instruções preserva uma transição mais gradual. A resolução privilegia implementações otimizadas e comprime as lentas. Os controles obtiveram 1,3417 e 13,1847.

## Repetibilidade

Três execuções completas consecutivas da referência escalar produziram JSON idênticos, SHA-256 `53228d62ac7b28b0ed5b93b5a7ff61b62033eb01553f7652ad9960f1c69301e9`. Amplitude e desvio padrão amostral da nota iguais a zero, sem variação de Ir ou pico em qualquer operação. Isso não exclui ruído em outros programas ou máquinas.

Em bench2, executar `judge/score.sh judge/reference` três vezes, salvando em results/final-ref1.json até final-ref3.json, e `judge/score.sh judge/vector` em results/vector.json. Repetir para runs-piloto2/{A1,B1,C1} em results/replay-{A1,B1,C1}.json. Usar `python3 -B judge/verify.py` para verificar âncoras e contadores e calcular dispersões. Executar `python3 -B judge/mutants.py` para os controles negativos e positivo.

## Reavaliação exploratória do piloto 2

| Sessão antiga | Anterior | Instruções novas / 80 | Memória nova / 20 | Total novo |
|---|---:|---:|---:|---:|
| A1 | 97,0962 | 62,3728 | 7,9858 | 70,3586 |
| B1 | 96,7196 | 59,2258 | 11,5203 | 70,7462 |
| C1 | 96,9089 | 60,6824 | 8,0292 | 68,7117 |

A amplitude cresce de 0,3766 para 2,0345 pontos (5,40 vezes), o desvio padrão amostral de 0,1883 para 1,0803. A memória antes dava 20 a todos. A economia de B1 agora compensa sua desvantagem em instruções frente a A1. A ordenação é sensível aos pesos. A amplitude segue aquém da margem prática de três pontos. Os resultados antigos eram conhecidos ao escolher a família de curvas. Nenhuma entrega entra no cálculo das âncoras ou na amostra nova. Não houve chamada ao Claude para reavaliar.

Os onze mutantes de corretude falharam nos casos previstos. O mutante de instruções extras elevou Ir nas cinco operações e caiu para 1,153. O controle com empate para baixo e borda preta passou com 1,3391.
