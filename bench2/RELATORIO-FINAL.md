# Delegar a implementação melhorou o resultado?

[Relatório completo, histórico e diagnóstico das falhas](RELATORIO-COMPLETO.md)

**Nesta configuração, as três sessões do gerente sofreram um corte interno de espera que não constava do protocolo. Nenhuma entrega passou. Solo e livre tiveram três acertos cada e a comparação entre eles foi inconclusiva.**

[Crítica do Claude](revisao/CRITICA-CLAUDE.md) · [Segunda revisão](revisao/CRITICA-CLAUDE-2.md) · [Respostas e orçamento atualizado](revisao/RESPOSTA.md)

## O que foi comparado

Queríamos saber se um modelo forte consegue produzir código melhor ou mais barato dirigindo modelos menores. Cada sessão começou em uma pasta vazia, sem receber soluções anteriores. Além de instruções diferentes, o Opus 5.6 com esforço médio recebeu [conjuntos de ferramentas e contextos distintos](RELATORIO-COMPLETO.md#o-que-mais-mudou-entre-variantes).

| Variante | Regra de trabalho |
|---|---|
| A · solo | Implementar diretamente, com a ferramenta de delegação bloqueada |
| B · gerente | Delegar toda a implementação e correções a Sonnet 5.6 e Haiku 5.5, podendo planejar, inspecionar e validar |
| C · livre | Escolher se delega e como dividir o trabalho |

A [tarefa](TASK.md) pede cinco operações de imagem em Nim. Cada execução teve 90 minutos e US$ 15 de custo estimado pelo Claude Code. O participante tinha 2.500 MiB no contêiner. O juiz usou 1 GiB para compilar e outro contêiner de 1 GiB para executar. A compilação podia durar até 120 segundos. Cada processo medido tinha limite de 128 MiB para o programa. Ver [protocolo](../agent.md) e [versões](dados/README.md).

O [pré-registro](PREREGISTRO.md) foi congelado antes de A1. A ordem balanceada dá a cada variante uma passagem por cada posição. Uma rodada independente é a unidade de análise, mesmo quando há vários agentes ou eventos de resultado. A nota é a medida primária. Uma falha de compilação, limite técnico ou divergência de um pixel zera a sessão. Entre soluções corretas, o Callgrind mede instruções por pixel em cinco lotes de 726.955 pixels, valendo até 16 pontos por operação. O Massif mede o maior pico de páginas mapeadas, valendo até 20. Menos instruções ou memória aumentam a nota. Instruções vetoriais podem tratar vários pixels de uma vez. O contador não mede ciclos ou latência.

## Resultados primários e medidas secundárias pré-registradas

As linhas estão na ordem de realização. Tempo é do primeiro evento do CLI ao último resultado, sem espera de cota, preparação ou avaliação. Usamos o custo acumulado desse último evento uma vez. Os dólares são estimativas do CLI, sem pressupor cobrança adicional no plano.

| Sessão | Nota / 100 | Entrega | US$ | Tempo | Delegações |
|---|---:|---|---:|---:|---:|
| A1 | 88,6908 | válida | 10,3479 | 71min15s | 0 |
| B1 | 0 | memória na compilação | 7,8775 | 62min02s | 9 |
| C1 | 87,4453 | válida | 10,4626 | 77min17s | 0 |
| B2 | 0 | pixels incorretos | 5,0700 | 27min46s | 6 |
| C2 | 88,7574 | válida | 10,0899 | 52min03s | 0 |
| A2 | 89,1629 | válida | 10,0491 | 63min09s | 0 |
| C3 | 69,1373 | válida | 8,4740 | 57min13s | 0 |
| A3 | 89,4891 | válida | 9,7792 | 64min50s | 0 |
| B3 | 0 | memória na compilação | 5,1723 | 23min45s | 8 |

### Correção após a revisão

O CLI encerrou tarefas de fundo dez minutos depois do último turno. Esse limite interno não constava da tarefa. Das [23 chamadas principais de B](dados/tabelas/delegacoes.csv), 22 foram assíncronas. O [aviso do CLI](dados/principal/logs/B2.err) indicava que a espera interna poderia ser ilimitada com `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0`. Não se aplicou essa mudança durante o estudo. O máximo externo de 90 minutos continuou valendo. A configuração de ferramentas, a concorrência, o modo de lançamento e a espera impedem atribuir o resultado ao ato de delegar isoladamente.

Corrigimos a contagem descritiva de turnos somando num_turns dos segmentos, em vez de usar apenas o último. B1 passou de 7 para 23 e B3 de 2 para 12. O custo continua vindo só do último resultado cumulativo. O [relatório completo](RELATORIO-COMPLETO.md) distingue a interrupção do OOM e detalha os controles exploratórios. Notas, tempo, custo e regra de comparação permanecem iguais.

### Medianas e intervalos observados

Cada célula resume **três sessões** pela mediana e pelos extremos [mínimo, máximo]. Esses extremos não são intervalos de confiança.

| Variante | Válidas | Nota | US$ | Tempo em minutos | Delegações | Turnos somados |
|---|---:|---:|---:|---:|---:|---:|
| A | 3/3 | 89,1629 [88,6908, 89,4891] | 10,05 [9,78, 10,35] | 64,84 [63,14, 71,25] | 0 [0, 0] | 68 [63, 77] |
| B | 0/3 | 0 [0, 0] | 5,17 [5,07, 7,88] | 27,76 [23,74, 62,04] | 8 [6, 9] | 12 [8, 23] |
| C | 3/3 | 87,4453 [69,1373, 88,7574] | 10,09 [8,47, 10,46] | 57,21 [52,05, 77,28] | 0 [0, 0] | 63 [56, 78] |

### Comparações planejadas

Cada diferença subtrai a segunda variante da primeira. A coluna de medianas usa as duas medianas separadas. Os demais valores mostram a diferença de nota dentro de cada bloco. A [tabela completa](analise/pares.csv) também mostra custo, segundos e delegações por bloco.

| Par | Δ nota mediana | Δ US$ mediano | Δ tempo mediano em s | Bloco 1 | Bloco 2 | Bloco 3 |
|---|---:|---:|---:|---:|---:|---:|
| A − B | +89,1629 | +4,8768 | +2.224,504 | +88,6908 | +89,1629 | +89,4891 |
| A − C | +1,7176 | −0,0409 | +457,736 | +1,2455 | +0,4055 | +20,3518 |
| B − C | −87,4453 | −4,9177 | −1.766,768 | −87,4453 | −88,7574 | −69,1373 |

- **A e C** ficaram na margem prática de três pontos. As faixas de custo se sobrepõem, impedindo o desempate pré-registrado. A superou C nos três blocos, mas apenas no terceiro a diferença ultrapassou a margem. C não delegou em nenhuma sessão.
- **A e B** ficaram além da margem. A maior mediana de A custou mais. Pela regra planejada, o custo adicional foi de US$ 0,0547 por ponto, dividindo a diferença de custos medianos pela diferença de notas medianas.
- **B e C** também ficaram além da margem. C custou US$ 0,0562 a mais por ponto adicional frente a B. Esses dois pares envolvem uma troca entre custo e nota. Não se declara vencedor simultâneo nos dois critérios.

H1 previa vantagem superior a três pontos de B sobre A e observamos o contrário. H2 acertou a proximidade das notas de C e A, mas C não reduziu o custo mediano. H3 previa maior duração de B. O contraste de duração observado tem sinal oposto. Como o CLI interrompeu tarefas nas três sessões, não se pode avaliar a previsão sobre a duração até concluir todo o trabalho ou isolar o custo de coordenação. Os gastos e tempos menores até o encerramento não demonstram economia para produzir uma solução válida.

### Desempenho entre as entregas corretas

Seis soluções passaram nos 42 lotes nativos e nos cinco lotes medidos pelos dois instrumentos. B não tem perfil primário válido. Em cada par de colunas aparecem as medianas de instruções por pixel e pontos. A soma de medianas separadas pode diferir da mediana do total.

| Operação | A Ir/pixel | A pontos | C Ir/pixel | C pontos |
|---|---:|---:|---:|---:|
| Reconstrução | 0,8829 | 14,0093 | 0,9373 | 13,7916 |
| Média | 1,6954 | 11,8347 | 1,8101 | 11,4186 |
| Sobel | 0,7660 | 13,9128 | 0,7866 | 13,8148 |
| Contraste | 1,4774 | 14,9528 | 1,6967 | 14,6470 |
| Distância | 0,9954 | 14,4437 | 1,1573 | 13,9658 |

O pico mediano foi 835.584 bytes em A e 1.204.224 em C, valendo 19,9158 e 19,6417 pontos. A fórmula contínua ainda comprime diferenças de memória nessa faixa. C3 executou 9.649.206 instruções, das quais 4.449.351 no contraste. Essa operação sozinha se aproximou do total de C1. Os [perfis](analise/perfis.csv) e [totais por sessão](analise/sessoes.csv) permitem conferir as diferenças.

### Falhas observadas

Os eventos [do bloco 1](dados/principal/results/events-1.txt) e [do bloco 3](dados/principal/results/events-3.txt) registram falta de memória (OOM) na compilação de B1 e B3, seguida de saída 137. Também houve eventos OOM nos contêineres de desenvolvimento dessas sessões. São processos separados. O juiz não chegou a medir pixels em B1 e B3.

[B2](dados/principal/results/B2/score.json) compilou e acertou 18 dos 42 lotes nativos. As implementações provisórias de [reconstrução](dados/principal/runs/B2/src/op1.nim), [contraste](dados/principal/runs/B2/src/op4.nim) e [distância](dados/principal/runs/B2/src/op5.nim) ainda escreviam zeros. Já o primeiro pixel do exemplo estava errado. Não há fundamento para atribuir esse zero à memória.

## Análises exploratórias

Estas análises ajudam a interpretar as falhas. Não substituem os resultados primários nem mudam o critério de decisão.

### Sensibilidade da compilação

Repeti somente o julgamento de B1 e B3, sem novas chamadas ao Claude ou edições nas entregas. O [script exploratório](sensitivity.py) aumentou apenas a memória do contêiner de compilação de 1 GiB para 2.500 MiB, igual à disponível ao participante. Mantive os 120 segundos e a execução em 1 GiB com o mesmo oráculo e os mesmos perfis.

| Entrega | Nota primária | Testes nativos com mais memória | Nota exploratória | Interpretação |
|---|---:|---:|---:|---|
| [B1](dados/sensibilidade/results/B1/sensitivity.json) | 0 | 42/42 | 80,1944 | Compilou e passou também nos cinco perfis |
| [B3](dados/sensibilidade/results/B3/sensitivity.json) | 0 | 39/42 | 0 | Compilou, mas errou a distância Manhattan no exemplo, em 5-strides e em distance-saturation |

B1 entregou um programa funcional que a configuração original impediu de testar. Em B3, mais memória revelou erros na distância Manhattan. A operação ainda estava em validação quando a tarefa de fundo foi interrompida. Mesmo substituindo hipoteticamente os resultados dos dois casos, B teria uma entrega válida em três e mediana zero. É uma verificação pontual, com uma recompilação por projeto, sem estimar a probabilidade de falha do compilador.

### Custo por ponto e por entrega válida

Dividi o custo total das três sessões de cada variante pela soma das notas e, separadamente, pelo número de entregas válidas. O denominador zero deixa ambas as razões de B indefinidas. Esses cálculos diferem do custo incremental entre medianas apresentado acima.

| Variante | US$ nas três sessões | Soma das notas | US$ por ponto | US$ por válida |
|---|---:|---:|---:|---:|
| A | 30,1761 | 267,3428 | 0,1129 | 10,0587 |
| B | 18,1198 | 0 | indefinido | indefinido |
| C | 29,0265 | 245,3400 | 0,1183 | 9,6755 |

C teve o menor custo médio por entrega válida, embora o custo mediano tenha sido ligeiramente maior que o de A. C3 foi barata e teve a menor nota válida. Em B, Opus custou US$ 5,3953, Sonnet US$ 12,4121 e Haiku US$ 0,3123. A e C usaram só Opus. Consulte [custos e tokens por modelo](analise/modelos.csv).

### Divisão de trabalho e decisões ambíguas

B delegou 23 vezes, 20 para Sonnet e três para Haiku. Sonnet recebeu a base, os algoritmos e revisões. Haiku recebeu os testes. As chamadas Bash do gerente incluíram sondagens temporárias do ambiente em B2 e B3. Não encontrei edição dos arquivos entregues pelo gerente, substituição de modelo ou desvio da linguagem na aplicação. Como no piloto 2, aceitei os pragmas em Nim e as declarações de intrínsecos e de interfaces do sistema. O custo isolado do retrabalho é desconhecido.

O CLI registrou que encerrou tarefas de fundo dez minutos após o último turno em [B1](dados/principal/logs/B1.err), [B2](dados/principal/logs/B2.err) e [B3](dados/principal/logs/B3.err). Ficaram interrompidas duas revisões em B1, quatro frentes de implementação em B2 e seis tarefas de agentes em B3. A espera pelo fim de todas as tarefas não se concretizou. O próprio retorno da ferramenta sugeria responder enquanto os agentes trabalhavam. O encerramento ocorreu antes dos 90 minutos e dos US$ 15. Isso ajuda a entender por que B gastou menos tempo e dinheiro. Não sabemos o resultado que teria obtido se todas as tarefas terminassem.

Nas sete sessões em que o juiz pôde inferir as duas escolhas, incluindo B2, houve sete empates arredondados para cima e sete bordas replicadas em Sobel. Os seis README de A e C explicitaram ambas as decisões. B não entregou README em nenhuma sessão. Os testes de B registram as escolhas em fórmulas ou comentários. B1 e B3 ficaram sem comportamento observável no julgamento principal. As recompilações exploratórias confirmaram as mesmas convenções. Não identifiquei contradições. Nenhuma dessas decisões recebeu pontos adicionais.

### O que acrescentam os pilotos anteriores

- No [piloto 1 de gestão em Python](dados/piloto1/results/PILOTO.md), as três sessões obtiveram 100. B delegou seis vezes, custou US$ 3,19 e levou 15min49s. A custou US$ 2,08 e C, US$ 1,84. Todas escolheram a mesma precedência de erros e a mesma política de ajuste de estoque. O teto da prova impede ordenar a qualidade das entregas.
- No [piloto 2 em Nim](dados/piloto2/results/PILOTO.md), as três passaram. B teve o menor pico de memória, o maior custo e o maior tempo. A escala antiga gerou amplitude de 0,3766 ponto. Com os mesmos contadores, a [escala nova](judge/VALIDACAO.md) gerou 2,0345 e mudou a liderança de A para B. C não delegou em nenhum dos dois pilotos.

Eram protocolos diferentes, cada um com uma sessão por variante. Os pilotos mostram que o gerente conseguiu entregar em outras condições. Seus resultados não entram nas nove observações.

## Integridade, desvios e orçamento

O pré-registro e os 30 hashes originais antecedem A1. A referência escalar gerou três JSON idênticos, com desvio observado zero na nota e sem variação nos contadores. Isso mede repetibilidade instrumental nessa referência. A calibração usou dois programas independentes das entregas, mas os resultados do piloto 2 eram conhecidos ao escolher a escala.

O operador sabia a ordem. O juiz automático recebeu os fontes sem rótulo da variante no contêiner. A leitura das notas e a auditoria das entregas ocorreram após cada bloco. Não houve alteração do juiz após o congelamento. A autorização inicial terminava no bloco 1. A autorização de 26/12 às 14h liberou o restante e a publicação. Um [lançador separado](continue.sh) habilitou os nomes dos blocos seguintes, conferiu o orçamento e registrou eventos sem editar os arquivos congelados.

A única repetição foi a [interrupção de C2](dados/interrupcoes/C2/README.md). A API rejeitou a sessão por esgotamento da cota de cinco horas. O diagnóstico revelou a mensagem de compilação da entrega parcial antes do fechamento do bloco. A rejeição documentada justificou a repetição em pasta vazia após renovação. O custo parcial ficou no orçamento, fora dos agregados das nove sessões. A partir dali o lançador aguardou a renovação quando a utilização prévia da janela já alcançava 40%. As esperas podem introduzir diferenças de horário e carga. Nenhuma sessão foi repetida por nota baixa ou falta de memória.

O [orçamento acumulado antes da revisão](analise/orcamento.csv) foi **US$ 99,5683 de US$ 150**. Foram US$ 7,1945 e US$ 11,5942 nos pilotos com preparação, US$ 77,3224 nas nove sessões, US$ 0,0809 no pré-teste atual e US$ 3,3763 na tentativa interrompida. Não houve renovação paga. Restaram US$ 50,43. Uma nova família balanceada não cabia com segurança nesse saldo, considerando o custo observado das nove sessões e o teto nominal de US$ 135 para outras nove.

## Limites da conclusão e decisão prática

Há três observações por condição, uma tarefa, uma imagem e uma combinação de modelos, ferramentas e limites. A ordem equilibra posições, mas não elimina variação entre horários, carga da máquina ou decisões do modelo. Os diagnósticos do CLI incluem avisos de modelo não reconhecido. Os eventos e o uso contabilizado registraram os modelos solicitados, sem evidência de substituição. Não há verificação independente do provedor. Não aplicamos testes de significância.

A comparação de B com A combina a divisão de trabalho, modelos menores, gestão, memória e o encerramento de tarefas pelo CLI. Não permite separar esses efeitos. Como C sempre trabalhou sozinho, não há observação de delegação voluntária efetiva. Também não há base para generalizar o resultado a outras tarefas ou afirmar que delegar sempre piora o código.

**Se a prioridade é entregar neste ambiente, usaria execução direta, sem exigir delegação.** A e C trabalharam diretamente em todas as sessões. A amplitude menor em A depende muito de C3 e não é critério pré-registrado de desempate. Não há base para preferir A a C. Para comparar delegação sem esse corte, é preciso um novo ensaio com espera e integração controladas.

## Reprodução

Execute `python3 bench2/analysis.py` na raiz do repositório para reconstruir as [tabelas](analise/) a partir dos [dados publicados](dados/README.md). O script confere os custos nos eventos finais, as contagens de delegações e a fórmula das notas válidas. O [README](../README.md) descreve a reprodução do juiz e as diferenças entre a cópia pública e os arquivos locais.
