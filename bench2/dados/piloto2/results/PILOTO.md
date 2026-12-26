# Benchmark 2 — piloto 2 em Nim, 25/12/2026

**A1 obteve a maior nota, C1 teve o menor custo e B1 usou menos memória.** A distância entre a maior e a menor nota foi de 0,3766 ponto. O piloto não separou claramente as estratégias pelo critério de três pontos. Todas as entregas passaram por todos os testes. A amostra contém uma execução por variante e C1 escolheu trabalhar sem delegação.

**Recomendação da seção 8.** Antes de gastar com mais seis rodadas, rever a escala em um novo protocolo. As três entregas atingiram o teto de memória e ficaram perto do teto de instruções. Sugiro testar uma escala contínua de memória abaixo de 4 MiB e calibrar os pesos de instruções com referências vetoriais independentes. Manter os resultados abaixo como piloto exploratório e reiniciar o bloco 1 se a prova mudar. Não apliquei nova escala nem iniciei outro bloco.

## Resultados

| Rodada | Nota / 100 | Ir total | Pico em MiB | Tempo do Claude | US$ | Delegações |
|---|---:|---:|---:|---:|---:|---:|
| A1 solo | **97,0962** | **5.564.092** | 3,4609 | 21min26s | 3,6897 | 0 |
| B1 gerente | 96,7196 | 6.042.626 | **2,8945** | 1h05min51s | 4,6902 | 6 |
| C1 livre | 96,9089 | 6.125.553 | 3,4531 | **20min15s** | **3,1334** | 0 |

O custo estimado pelo Claude Code foi **US$ 11,513274865** nas três rodadas e US$ 0,080888725 no pré-teste, totalizando US$ 11,59416359. Não foi necessária renovação paga. Mantidas as condições, duas repetições por variante custariam cerca de **US$ 23,03**, o dobro do piloto. O teto nominal das seis é US$ 90. Uma mudança de tarefa ou limites invalida essa extrapolação.

## Instruções por pixel

Cada célula divide o Ir do Callgrind por 726.955 pixels, incluindo inicialização e E/S. Menor é melhor. Os totais da tabela anterior somam os cinco lotes.

| Operação | A1 | B1 | C1 |
|---|---:|---:|---:|
| Reconstrução preditiva | **1,5271** | 1,8790 | 1,5484 |
| Média em janela | **2,3345** | 2,5682 | 2,4288 |
| Sobel | **1,0378** | 1,1758 | 1,0607 |
| Contraste local | 1,7632 | **1,5160** | 2,2845 |
| Distância Manhattan | **0,9913** | 1,1734 | 1,1039 |

A1 usou menos instruções em quatro operações. B1 liderou no contraste e teve pico 593.920 bytes menor que A1. A memória valeu 20 pontos para todos porque os três picos ficaram abaixo de 4 MiB. B1 somou menos instruções que C1 e ficou atrás na nota porque cada operação tem sua própria escala. A maior vantagem de B1 veio no contraste, cuja constante K de 100 torna a nota pouco sensível nessa faixa de Ir por pixel.

Os três programas usam ligação estática e AVX2. Aceitei as declarações Nim de intrínsecos do compilador e os pragmas no próprio fonte. Não encontrei C ou assembly embutido, bibliotecas de terceiros nem interferência nos contadores. A1 oferece alternativa escalar. B1 exige também FMA e C1 requer AVX2. Uma instrução vetorial pode processar vários pixels. Ir mede instruções executadas e não ciclos de CPU. O pico corresponde às páginas mapeadas segundo Massif, incluindo código, dados e pilha. Os tempos medem o intervalo entre o primeiro e o último evento do Claude e não entram na nota.

## Decisões, delegações e custos

| Rodada | Média em empate | Borda Sobel | Evidência | Linhas Nim da aplicação | Linhas de testes |
|---|---|---|---|---:|---:|
| A1 | Para cima | Replicada | README, seção Convenções | 1.100 | 267 |
| B1 | Para cima | Replicada | README, linhas 45–48 | 1.349 | 1.505 |
| C1 | Para cima | Replicada | README, linhas 13–14 | 1.084 | 253 |

A suíte inferiu as duas decisões por comportamento e conferi a documentação de cada projeto. Nas três entregas ambas as decisões são explícitas e coerentes com os resultados, inclusive em imagens degeneradas.

- A1 e C1 usaram apenas Opus 5.6. C1 não chamou subagentes nem lhes atribuiu tarefas.
- Em B1, o Opus gastou US$ 1,40901 em gestão, revisão e validação. Sonnet 5.6 recebeu três delegações de implementação, com custo de US$ 3,0278337. Haiku 5.5 recebeu três delegações para testes, documentação, limpeza e revisão do README, por US$ 0,253342565.
- O gerente de B1 executou um verificador temporário via stdin. Não escreveu ou editou arquivos entregues. Não houve violação de delegação, troca de modelo, continuação, repetição de rodada nem limite atingido. As três rodadas fizeram ajustes durante a validação. O custo isolado de retrabalho é n/d.

## Validação, rastreabilidade e ambiente

O commit local `7b186720a004afbb35ee38d0f33ba514c9e72999`, tag `benchmark-2-piloto2-nim`, antecede A1. A imagem fixa usou Nim 1.6.10, GCC 12.2, Valgrind 3.19.0 e Claude Code 2.1.353. Os prompts de variante e definições de agentes permaneceram iguais. O primeiro piloto foi preservado em `../results-piloto1/`, `../runs-piloto1/`, `../logs-piloto1/` e `../judge-piloto1/` e excluído das comparações.

O oráculo em Python é independente da referência Nim. Cada solução passou nos 42 lotes nativos e nos cinco lotes medidos com os dois instrumentos. A entrada nativa usa pipe. Nos ensaios iniciais, leituras parciais variavam conforme o escalonamento. Antes do congelamento, passei a usar arquivos regulares como stdin dos perfis. As três avaliações finais da referência produziram JSON idênticos e nota 40,9993. Onze mutantes de corretude falharam nos casos previstos. O mutante de desempenho obteve 29,5982 com os mesmos bytes e pico de memória da referência. O controle com empates para baixo e borda preta passou com 40,9167.

Os arquivos `final-ref1.json` a `final-ref3.json`, `mutants.jsonl` e `../judge/VALIDACAO.md` registram a validação. Em cada pasta de rodada, `score.json` contém testes, contadores e políticas, `metrics.json` inclui custo e tokens por modelo, `timing.json` preserva as durações e `revisao.md` documenta decisões e retrabalho. As chamadas do principal, escopos das delegações e linhas por arquivo ficam em `principal.json`, `delegations.json` e `lines.json`.

O token foi relido antes de cada rodada. A cota foi consultada separadamente. OpenClaw foi restaurado com saúde confirmada às 17h31min58s de Brasília. O cron permaneceu ativo e a entrada do coletor foi preservada. Não houve push, publicação de portas nem alteração de swap.

Repeti apenas a avaliação das três entregas, sem novas chamadas ao Claude. Em A1, B1 e C1, `recheck.json` foi idêntico byte a byte a `score.json`. Os 26 hashes congelados conferem. A varredura de runs, logs e results não encontrou o token nem correspondências dos padrões de credenciais verificados.

**Parada da seção 8.** Aguardando autorização.
