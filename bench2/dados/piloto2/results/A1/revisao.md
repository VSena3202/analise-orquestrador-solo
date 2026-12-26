# A1 — solo

Opus 5.6 sem delegação. A solução passou nos 42 lotes nativos e nos cinco lotes em Callgrind e Massif. Sem falhas, repetição ou limites atingidos. O README, seção Convenções, explicita média com empate para cima e Sobel com replicação. Ambas as políticas conferem com o observado.

O programa usa uma arena de trabalho, blocos vetoriais e ligação estática. O código Nim declara intrínsecos do compilador por importc e seleciona AVX2 pelas capacidades da CPU. Aceitei essas declarações e pragmas locais por não embutirem implementação estrangeira, assembly ou biblioteca externa. A mesma interpretação vale para todos. Ir conta uma instrução vetorial uma vez, independentemente do número de pixels tratados. O pico ficou abaixo da âncora de 4 MiB.

O log registra ajustes em arredondamento, acesso em bordas e reconstrução, seguidos por verificações numéricas, testes e novas medições. Ver comandos 3–8 e 14–18 de principal.json. Custo isolado do retrabalho n/d. Não houve perda de corretude a revisar.
