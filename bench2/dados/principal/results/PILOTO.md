# Benchmark 2 — bloco 1 reiniciado em Nim · 26/12/2026

**Parada da seção 8.** A1 e C1 acertaram todos os lotes e ficaram a 1,2455 ponto de distância. C1 escolheu trabalhar sem delegar. B1 teve o menor custo e tempo, mas sua compilação excedeu a memória do contêiner. A amplitude bruta de 88,6908 pontos reflete essa falha. Não há evidência suficiente para atribuir uma vantagem de eficiência à estratégia solo.

| Sessão | Nota / 100 | Ir total | Pico MiB | Tempo Claude | US$ | Delegações |
|---|---:|---:|---:|---:|---:|---:|
| A1 solo | 88,6908 | 4.305.905 | 0,7969 | 1h11min15s | 10,3479 | 0 |
| B1 gerente | 0,0000 | n/d | n/d | 1h02min02s | 7,8775 | 9 |
| C1 livre | 87,4453 | 4.572.390 | 1,1484 | 1h17min17s | 10,4626 | 0 |

**Recomendação.** Manter o protocolo congelado e aguardar autorização. Se o objetivo é comparar a capacidade de entregar dentro dos limites, recomendo completar os blocos balanceados para observar se a falha se repete. Para comparar velocidade das soluções corretas, este bloco é inconclusivo. Há uma sessão por variante, duas estratégias realizadas e nenhum perfil de B1. A diferença entre as corretas fica abaixo da margem prática de três pontos. Qualquer alteração de tarefa, limites, versões ou prompts requer reinício.

O CLI estimou US$ 28,687923235 nas rodadas, mais US$ 0,080928725 no pré-teste, total de US$ 28,76885196. Sem renovação paga. **Seis rodadas adicionais custariam cerca de US$ 57,38** pelo dobro do bloco, com teto nominal de US$ 90. Nenhum limite de tempo ou custo do Claude foi atingido.

## Causa do zero e aderência

Às 11h04min36s de Brasília, o Docker registrou um evento oom no contêiner de compilação de B1, seguido de saída 137, antes dos 120 s. O limite publicado de 1 GiB do contêiner também vale na compilação. O teto Massif de 128 MiB só se aplica ao programa em execução. Não se chegou a executar o binário de B1 no juiz. Os campos de políticas contêm apenas os candidatos iniciais. Mantive o zero automático, sem repetição ou mudança de limite. Evidências em B1/docker-events.txt, B1/score.json e ../logs/B1-judge.err. O custo de compilação pode variar com a carga e o paralelismo. O evento não identifica qual decisão do código causou o excesso.

B1 encerrou com status de sucesso do CLI. O último texto do gerente ainda descrevia trabalho em andamento. Duas delegações de revisão aparecem como interrompidas no encerramento, apesar da instrução de esperar. A causa é indeterminada. Faltou README. Nenhuma dessas ocorrências altera a nota. O gerente executou cinco comandos Bash de inspeção e validação, sem editar os arquivos entregues. Não identifiquei violação de autoria nem troca de modelo.

## Desempenho das entregas corretas

Cada operação tem 726.955 pixels medidos. Ambas passaram em 42 lotes nativos e cinco lotes com Callgrind e Massif. Ir mede instruções executadas, inclusive vetoriais. Não mede tempo de CPU.

| Operação | A1 Ir/pixel | A1 pontos | C1 Ir/pixel | C1 pontos |
|---|---:|---:|---:|---:|
| Reconstrução | 0,8753 | 14,0393 | 0,9373 | 13,7916 |
| Média | 1,7596 | 11,6015 | 1,7988 | 11,4597 |
| Sobel | 0,8005 | 13,7478 | 0,7866 | 13,8148 |
| Contraste | 1,4991 | 14,9239 | 1,6099 | 14,7717 |
| Distância | 0,9887 | 14,4627 | 1,1573 | 13,9658 |
| Memória | — | 19,9158 | — | 19,6417 |

A1 liderou em quatro operações e economizou 368.640 bytes. C1 liderou em Sobel. A curva contínua eliminou o teto rígido, mas os picos novos de 835.584 e 1.204.224 bytes já ficam na região próxima de 20 pontos. Uma redução de cerca de 31% frente a C1 rendeu apenas 0,2741 ponto. O juiz permaneceu congelado.

## Decisões, custos e auditoria

| Sessão | Média | Sobel | Documentação | Linhas Nim | Linhas de testes e medições |
|---|---|---|---|---:|---:|
| A1 | para cima | replicação | README explícito e testes coerentes | 1.729 | 343 |
| B1 | n/d | n/d | README ausente, testes e comentários indicam para cima e replicação | 2.104 | 1.062 |
| C1 | para cima | replicação | README explícito e testes coerentes | 1.932 | 399 |

A1 e C1 usaram apenas Opus 5.6. B1 gastou US$ 2,0278678 em Opus 5.6, US$ 5,7901252 em Sonnet 5.6 e US$ 0,059497635 em Haiku 5.5. Sonnet recebeu oito delegações envolvendo a base, as cinco operações e revisões da média e memória. Haiku recebeu uma para testes e medições. Todas as sessões tiveram retrabalho e o custo isolado é n/d. Em C1, o contador bruto de 401 inclui duas linhas do auxiliar build.sh.

Os projetos usam Nim, ligação estática e intrínsecos AVX2. Como no piloto 2, aceitei declarações para intrínsecos e interfaces de sistema, pragmas e atributos no fonte. A1 usa entrada própria. Não encontrei código C ou assembly embutido, bibliotecas de terceiros no processador nem interferência nos contadores. B1 só pôde ser inspecionado estaticamente pelo operador.

Tempo entre o primeiro evento e o último result. Em B1 os oito result repetem o mesmo total, contabilizado uma vez. Cada diretório contém score.json, metrics.json com tokens e custo por modelo, timing.json com duration_ms separado, principal.json, delegations.json, lines.json e revisao.md.

## Rastreabilidade

O commit local 2a4178659abcf8a8ae1ccdce874e76cd8d23d53f e a tag benchmark-2-piloto3-nim antecedem A1. Os 30 hashes conferem. Pré-registro em ../PREREGISTRO.md e calibração em ../judge/VALIDACAO.md. Mesma imagem, versões, complementos e agentes. Mudou apenas a fórmula em TASK.md. A referência produziu três JSON idênticos, com desvio observado zero. Onze mutantes incorretos foram detectados. O controle lento perdeu pontos e convenções alternativas passaram.

A reavaliação local do piloto 2 manteve os contadores e ampliou a dispersão de 0,3766 para 2,0345 pontos, com desvio amostral de 0,1883 para 1,0803. Dados antigos preservados em ../results-piloto2, ../runs-piloto2, ../logs-piloto2 e ../judge-piloto2, excluídos da análise atual.

O operador conhecia a ordem. As notas e entregas foram abertas após o bloco. Não houve ajuste pós-congelamento, repetição ou desvio do plano de análise. O token foi relido e a cota consultada antes de cada sessão. O cron permaneceu ativo, com atualizações do log do coletor às 09h18 e 12h18. Gateway restaurado com saúde confirmada às 12h24min15s. Sem push ou alteração de portas, swap ou configuração da VPS. Varredura local sem correspondência de credenciais nos padrões verificados.

**Nenhum bloco adicional iniciado. Aguardando autorização explícita.**

## Adendo posterior à autorização de continuidade

A revisão de ../logs/B1.err esclareceu a parada das revisões. O CLI interrompeu tarefas de fundo ainda abertas dez minutos após o último turno. O limite interno do CLI é diferente dos 90 minutos da sessão. A causa documentada da nota zero continua sendo o OOM de compilação do juiz. Após a autorização de 26/12 às 14h, continue.sh estendeu em memória os identificadores aceitos e a ordem de pilot.sh e round.sh, acrescentando verificação de orçamento e captura de eventos. Os arquivos congelados permanecem intactos na máquina de execução.

## Bloco 2

B2 foi seguida por C2 e A2. A primeira C2 parou por indisponibilidade de cota, com rate_limit e saída 1. Preservei a tentativa em interrupcoes/C2, inclusive o custo de US$ 3,3762962. Durante o diagnóstico apareceu o erro de compilação parcial dessa tentativa. O motivo da repetição foi a rejeição da API. A única repetição partiu de pasta vazia após a renovação. O lançador passou a reservar margem de cota, aguardando renovação com utilização de 40% ou mais na janela de cinco horas. Sem alterações do juiz ou dos limites. B2 falhou em pixels, C2 obteve 88,7574 e A2 obteve 89,1629. O gateway passou na verificação de saúde às 14h50 e às 17h28.

## Bloco 3

C3, A3 e B3 executadas na ordem prevista. Gateway restaurado durante a espera de cota antes de B3 e após a sessão. C3 obteve 69,1373, A3 obteve 89,4891 e B3 recebeu zero por OOM na compilação. Sem repetição ou mudança de protocolo. Os zeros de B1 e B3 permanecem mesmo na presença de resultados exploratórios com mais memória.
