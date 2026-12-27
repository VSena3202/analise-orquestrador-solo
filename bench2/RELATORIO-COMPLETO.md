# Quando vale a pena delegar código a modelos menores?

**Nesta configuração, as três sessões do gerente sofreram um corte interno de espera que não constava do protocolo. Nenhuma entrega passou. Solo e livre tiveram três acertos cada e a comparação entre eles foi inconclusiva.** Na prática, o modelo livre escolheu trabalhar sozinho em todas as oportunidades da série principal.

[Resumo](RELATORIO-FINAL.md) · [Pré-registro](PREREGISTRO.md) · [Índice dos dados](dados/LEIAME-DADOS.md) · [CSVs](dados/tabelas/) · [Tabelas reproduzíveis](analise/)

[Primeiro parecer adversarial](revisao/CRITICA-CLAUDE.md) · [Segunda revisão](revisao/CRITICA-CLAUDE-2.md) · [Resposta ponto a ponto e mudanças](revisao/RESPOSTA.md)

As três falhas não são evidências independentes de incapacidade técnica. Há um mecanismo operacional comum e diferentes obstáculos observáveis. Um programa funcionou quando ganhou mais memória para compilar. Outro ainda continha rotinas provisórias que escreviam zeros. O terceiro ainda estava em desenvolvimento quando foi interrompido e o juiz só conseguiu testar seus pixels com mais memória para compilar. Os três sofreram interrupções de tarefas em segundo plano. Assim, a experiência mede o que foi entregue pela combinação de modelos, instruções, limites e ferramenta. O efeito isolado de delegar continua em aberto. [Sessões](dados/completo/sessoes.json) · [Sensibilidade](dados/sensibilidade/results/)

## Como ler e verificar este relato

Para análise própria, abra [sessões e tentativas](dados/tabelas/sessoes.csv), [delegações](dados/tabelas/delegacoes.csv), [operações](dados/tabelas/operacoes.csv) e [eventos Docker](dados/tabelas/eventos_docker.csv). Os [dicionários](dados/LEIAME-DADOS.md) explicam os campos vazios, a tentativa por cota e os cenários. O custo de cada delegação não foi registrado pelo CLI. Os totais por modelo estão na tabela de sessões.

Cada identificador combina a variante e o bloco. B1 do piloto e B1 do reinício pertencem a séries distintas. Salvo quando o título indica outra fase, os resultados são do reinício. Uma sessão é uma observação. Pixels, testes e chamadas de agente não aumentam o tamanho da amostra.

As fontes abaixo valem para todos os valores nas tabelas e no texto correspondente. As contas usam os valores armazenados antes do arredondamento de apresentação. Nas linhas de sessão, o link abre os arquivos de origem.

| O que conferir | Fonte em dados e caminho até o registro |
|---|---|
| Histórico e regras | [Benchmark inicial](dados/completo/benchmark1.json), [documentos públicos de origem](dados/completo/documentos.json), [piloto de gestão](dados/piloto1/results/PILOTO.md), [piloto Nim](dados/piloto2/results/PILOTO.md) e [diário do reinício](dados/principal/results/PILOTO.md) |
| Números individuais e derivados | [Sessões](dados/completo/sessoes.json), [medianas e extremos](dados/completo/variantes.json) e [pastas de cada sessão](dados/principal/results/). Em cada pasta, score.json traz pixels, perfis e nota, metrics.json traz o último custo, modelos e contagens, timing.json traz os horários |
| Trabalho dos agentes | [Logs](dados/principal/logs/), [projetos](dados/principal/runs/) e, nas pastas de resultados, delegations.json, principal.json, revisao.md e lines.json |
| Exceções | [Tentativa interrompida](dados/interrupcoes/C2/README.md), [recompilações](dados/sensibilidade/results/) e [registro das execuções exploratórias](dados/sensibilidade/logs/sens.log) |

Os arquivos em [dados/completo](dados/completo/) são extratos derivados, gerados por [fontes_completo.py](fontes_completo.py). Permitem localizar cada afirmação, sem constituir uma segunda medição. As fontes primárias continuam nas pastas de cada série.

## Pergunta, hipóteses e critério de escolha

O mesmo modelo forte é mais eficaz programando diretamente ou dirigindo modelos menores? E se ele mesmo puder decidir? Para o usuário de um programa, receber uma solução correta dentro dos limites é condição para aproveitar qualquer ganho de velocidade. Por isso a nota combina uma porta de entrada de corretude com eficiência do programa. Custo e tempo de produção são medidas separadas.

O [plano anterior à primeira sessão](dados/completo/documentos.json) fixou as previsões abaixo.

| Hipótese | Previsão verificável | Observação que a contrariaria |
|---|---|---|
| H1 | A mediana de B excede a de A em mais de três pontos | B empata, perde ou melhora até três pontos |
| H2 | C fica a até três pontos de A e custa menos | A nota sai da margem ou o custo não diminui |
| H3 | B demora mais do que A pela coordenação | A duração mediana de B é igual ou menor |

A comparação B–C não tinha direção prevista. A margem de três pontos é uma decisão prática herdada do protocolo. Não vem de uma estimativa de significância. Até esse limite, inclusive, custo só desempata se o maior custo de uma opção ficar abaixo do menor da outra. Fora dele, prefere-se a maior nota mediana se o custo mediano não for maior. Caso contrário, relata-se o custo adicional dividido pela diferença de notas. A frequência de entregas válidas explica os zeros. Não é um segundo critério primário introduzido depois.

## Como o estudo chegou a este desenho

### Benchmark inicial · um chat com componentes acoplados

O [primeiro enunciado](../bench/TASK.md) pedia um aplicativo de chat com interface, API, banco de dados e respostas em fluxo. O trabalho foi feito em Windows com Git Bash. As seis sessões seguiram A1, B1, B2, A2, A3, B3. Cada uma ficou com 95 pontos e perdeu o critério Ruff. Em B houve quatro delegações e uma chamada de correção por sessão. O relatório anterior atribuiu vantagem a A pelo custo e pelo tempo.

| Medida | A, n = 3 | B, n = 3 |
|---|---:|---:|
| Mediana do custo em US$ [mínimo, máximo] | 0,99886 [0,93336, 1,01073] | 1,26127 [1,24107, 1,34295] |
| Mediana de segundos [mínimo, máximo] | 329,20 [316,95, 343,19] | 864,08 [600,09, 865,92] |

[Metadados extraídos](dados/completo/benchmark1.json) · [Relato e auditoria originais](dados/completo/documentos.json)

Esse antecedente motivou uma pergunta mais exigente. Se a entrega exige integrar componentes estreitamente ligados, o gerente pode gastar mais esforço em coordenação. Uma prova maior e uma condição livre ajudariam a observar se o próprio modelo escolhe dividir o trabalho. Essa é uma leitura retrospectiva das mudanças, não uma hipótese registrada à época. O ensaio inicial usou outra máquina, outro domínio e outra regra de custos. Fica fora do orçamento que começa no piloto de gestão.

### Piloto de gestão de produção · a qualidade encostou no máximo

O [primeiro piloto do Benchmark 2](dados/piloto1/results/PILOTO.md) introduziu a condição C e uma aplicação de produção com estoque, roteiros, ordens e rastreabilidade. Passou-se a usar contêineres. A prova combinava 90 pontos em 45 verificações HTTP com 10 de qualidade. A, B e C atingiram 100. Os testes próprios variaram bastante sem separar as notas.

| Variante, uma tentativa cada | Testes próprios | Cobertura | US$ | Tempo | Delegações |
|---|---:|---:|---:|---:|---:|
| [A](dados/piloto1/results/A1/) | 102 | 99,70% | 2,0795 | 13min49s | 0 |
| [B](dados/piloto1/results/B1/) | 141 | 99,40% | 3,1944 | 15min49s | 6 |
| [C](dados/piloto1/results/C1/) | 75 | 99,90% | 1,8397 | 10min26s | 0 |

B distribuiu implementação entre quatro chamadas de Sonnet e configuração, documentação e correção entre duas de Haiku. Na ausência simultânea de estrutura e roteiro, todos retornaram `BOM_MISSING`. Um ajuste positivo de saldo não criou serial extra em nenhum projeto. O documento SPEC.md de B explicitou o ajuste, C o deixou implícito e A não o explicou. Ver [quadro de ambiguidades e arquivos citados](dados/piloto1/results/PILOTO.md). O teto impedia saber qual programa poderia ir além. A fase seguinte ofereceu operações separáveis e passou a medir trabalho executado pela máquina.

### Piloto Nim · o teto mudou de lugar

A [primeira prova de imagens](dados/piloto2/results/PILOTO.md) usou as mesmas operações do reinício. O ganho de uma implementação que processa vários pixels por instrução foi muito maior do que as constantes iniciais pressupunham. Cada operação rendia `16 K/(K+I)`, com K de 25, 45, 40, 100 e 30. Qualquer pico até 4 MiB recebia os 20 pontos de memória. Os três caíram nessa região. Ver [fórmula antiga](dados/piloto2/judge/score.py).

| Sessão antiga | US$ | Tempo | Pico MiB | Nota original | Mesma entrega na fórmula nova |
|---|---:|---:|---:|---:|---:|
| [A](dados/principal/results/replay-A1.json) | 3,6897 | 21min26s | 3,4609 | 97,0962 | 70,3586 |
| [B](dados/principal/results/replay-B1.json) | 4,6902 | 1h05min51s | 2,8945 | 96,7196 | 70,7462 |
| [C](dados/principal/results/replay-C1.json) | 3,1334 | 20min15s | 3,4531 | 96,9089 | 68,7117 |

A amplitude passou de 0,3766 para 2,0345 e o desvio padrão amostral de 0,1883 para 1,0803. A economia de memória de B inverteu a liderança, mas a amplitude continuou abaixo da margem. O contraste de B era eficiente e pouco valorizado na regra anterior. B delegou três vezes a cada auxiliar e entregou corretamente. C trabalhou sozinho. Todos explicitaram empate para cima e replicação. [Contadores originais](dados/piloto2/results/) · [Registro da mudança](dados/completo/documentos.json)

A reavaliação não requereu novos participantes. Como a fórmula anunciada influencia a estratégia, reaproveitar esses três resultados como amostra principal misturaria incentivos. Por isso a prova foi reiniciada com nova publicação da fórmula e pré-registro. Os dois pilotos são evidência exploratória. A capacidade de B de acertar sob outras condições é um contraponto importante às falhas seguintes.

### Reinício e andamento dos blocos

| Ordem em cada bloco | O que aconteceu | Fonte operacional |
|---|---|---|
| A1 → B1 → C1 | A e C acertaram. B excedeu memória na compilação. Houve parada para autorização antes de prosseguir | [Diário](dados/principal/results/PILOTO.md) e [log](dados/principal/logs/bloco.log) |
| B2 → C2 → A2 | B errou pixels. A API interrompeu a primeira C2. Após renovação, a repetição de C2 e A2 passaram | [Log](dados/principal/logs/bloco2.log) e [interrupção](dados/interrupcoes/C2/results/C2/) |
| C3 → A3 → B3 | C e A passaram. Houve espera de cota antes de B. B teve falha de compilação | [Log](dados/principal/logs/bloco3.log) e [eventos](dados/principal/results/events-3.txt) |

A ordem cíclica balanceia posição, com cada variante no começo, meio e fim uma vez. Não randomiza o horário nem cobre todas as ordens possíveis. As próximas seções tratam somente das sessões principais, salvo indicação explícita.

## Método e instrumento

Queríamos saber se um modelo forte consegue produzir código melhor ou mais barato dirigindo modelos menores. Cada sessão começou em uma pasta vazia, sem receber soluções anteriores. Além de instruções diferentes, o Opus 5.6 com esforço médio recebeu conjuntos de ferramentas e contextos distintos.

| Variante | Regra de trabalho |
|---|---|
| A · solo | Implementar diretamente, com a ferramenta de delegação bloqueada |
| B · gerente | Delegar toda a implementação e correções a Sonnet 5.6 e Haiku 5.5, podendo planejar, inspecionar e validar |
| C · livre | Escolher se delega e como dividir o trabalho |

A [tarefa](TASK.md) pede cinco operações de imagem em Nim. Cada execução teve 90 minutos e US$ 15 de custo estimado pelo Claude Code. O participante tinha 2.500 MiB no contêiner. O juiz usou 1 GiB para compilar e outro contêiner de 1 GiB para executar. A compilação podia durar até 120 segundos. Cada processo medido tinha limite de 128 MiB para o programa. Ver [protocolo](../agent.md) e [versões](dados/README.md).

O [pré-registro](PREREGISTRO.md) foi congelado antes de A1. A ordem balanceada dá a cada variante uma passagem por cada posição. Uma rodada independente é a unidade de análise, mesmo quando há vários agentes ou eventos de resultado. A nota é a medida primária. Uma falha de compilação, limite técnico ou divergência de um pixel zera a sessão. Entre soluções corretas, o Callgrind mede instruções por pixel em cinco lotes de 726.955 pixels, valendo até 16 pontos por operação. O Massif mede o maior pico de páginas mapeadas, valendo até 20. Menos instruções ou memória aumentam a nota. Instruções vetoriais podem tratar vários pixels de uma vez. O contador não mede ciclos ou latência.

### O que mais mudou entre variantes

| Variante | Ferramentas anunciadas em init | Monitor | Tokens de entrada na primeira resposta, incluindo cache |
|---|---:|---|---:|
| A | 22 | sim | 17.871 |
| B | 3 | não | 9.937 |
| C | 23 | sim | 20.373 |

Os [registros iniciais das nove sessões](dados/completo/sessoes.json) repetem os mesmos números dentro de cada variante. Somam-se input_tokens, cache_creation_input_tokens e cache_read_input_tokens da primeira mensagem assistente. É uma aproximação da entrada inicial e não uma medição de memória física. O [lançador](launch.py) seleciona o perfil gerente em B. A [configuração](agents-b.json) tem instrução interna vazia para esse perfil e limita ferramentas. O evento inicial de B anuncia Task, Read e Bash. A composição do contexto e os mecanismos de espera são fatores de confusão. Mesmo sem delegar, A e C não são condições idênticas.

### O contrato em linguagem direta

A entrada traz quadros de câmera monocromática em sequência. O programa lê operação, raio e dimensões antes dos pixels. O [contrato preservado](dados/completo/documentos.json) limita cada eixo a 2.048 pixels, a janela a raio 63 e cada processo a 64 quadros e 8.388.608 pixels. Há uma compilação prescrita em Nim. O participante entrega fontes, testes e README. A entrada pode vir de um pipe. Os resultados chegam como bytes consecutivos, sem cabeçalhos.

| Operação | Ideia | Um erro que o juiz procura |
|---|---|---|
| Reconstrução | Recuperar pixels somando resíduos a previsões de vizinhos já reconstruídos | Errar a prioridade em empates do preditor ou truncar cedo |
| Média | Calcular média em uma janela recortada à imagem | Dividir pela área cheia nas bordas ou arredondar em duas etapas |
| Sobel | Medir contornos a partir de gradientes horizontal e vertical | Esquecer um gradiente ou usar limite de saturação errado |
| Contraste | Subtrair mínimo de máximo da janela | Reaproveitar um extremo que já saiu dela |
| Distância | Medir a distância Manhattan até o zero mais próximo, limitada a 255 | Ignorar fontes à direita ou não saturar quando não há fonte |

O juiz compila uma cópia de fontes em contêiner sem rede e usa outro para executar. Um oráculo independente em Python calcula cada saída. O conjunto compatível de convenções de empate e borda é reduzido quadro a quadro. Uma escolha coerente é aceita dentro do conjunto implementado. A lista finita pode deixar de fora outra interpretação defensável. A documentação é auditada separadamente. Os testes incluem imagens degeneradas, quadros mistos, extremos, larguras fora dos múltiplos vetoriais e lotes de desempenho. Nos nativos a entrada é por pipe. Nos perfis, arquivo regular evita variação de leituras curtas observada nos ensaios. O juiz exige igualdade entre a saída medida com os dois instrumentos. Tempo nativo de até 60 s e instrumentado de até 180 s são salvaguardas. [Contrato e validação](dados/completo/documentos.json) · [Casos efetivos](dados/principal/results/final-ref1.json) · [Implementação](judge/score.py)

### De contadores a pontos

Para cada operação, I é o total de instruções executadas dividido pelos pixels de saída, incluindo início do processo e E/S. Para cada solução válida, P é o maior dos cinco picos em bytes, incluindo páginas de código, dados e pilha. Some os termos abaixo e arredonde só o resultado a quatro casas.

- Instruções por operação dão `16 / (1 + (I/K)²)`. Em I igual a K obtêm-se 8 pontos.
- Memória dá `20 / (1 + (P/3276800)⁴)`. Em 3.276.800 bytes obtêm-se 10 pontos.

Se o programa não supera a corretude, não há contadores válidos de desempenho. Um zero de nota não quer dizer que o programa consumiu zero instruções ou zero memória. [Regra e coeficientes](dados/completo/documentos.json)

| Operação | Ir escalar | Ir da referência com vetorização automática | K congelado |
|---|---:|---:|---:|
| Reconstrução | 22.328.315 | 7.390.139 | 2,3422 |
| Média | 33.238.303 | 27.061.705 | 2,8577 |
| Sobel | 271.912.219 | 3.980.181 | 1,9778 |
| Contraste | 126.855.155 | 110.809.705 | 5,5827 |
| Distância | 37.428.242 | 13.489.334 | 3,0324 |

Fontes da calibração e do ruído em [escalar 1](dados/principal/results/final-ref1.json), [2](dados/principal/results/final-ref2.json), [3](dados/principal/results/final-ref3.json), [vetorizada](dados/principal/results/vector.json) e [memória de cálculo](dados/completo/documentos.json).

Dividindo cada coluna de Ir por 726.955 obtemos as taxas S e V. O protocolo tomou o menor entre S/16 e V/4 como alvo T por operação. K é a raiz quadrada de T vezes a mediana dos cinco T, com quatro casas. Isso aproxima os alvos extremos do centro. O fator 16 foi inspirado no número de valores de 16 bits por vetor AVX2. O fator 4 supõe espaço adicional para otimização. São escolhas de projeto. O pico do segundo controle define o centro da curva de memória. Os controles simples tiveram notas 1,3417 e 13,1847. A escala privilegia implementações muito otimizadas, com pouca resolução no outro extremo.

As três avaliações escalares geraram arquivos idênticos, amplitude e desvio padrão amostral de nota iguais a zero, sem diferença nos contadores por operação. Essa repetibilidade nada diz sobre a variabilidade das decisões do modelo. O custo de compilação perto do limite também pode variar.

Nos [testes de mutação](dados/principal/results/mutants.jsonl), cada mutante introduz um defeito conhecido para saber se o juiz o percebe. Os onze negativos falharam no caso escolhido. Houve alterações de largura, preditor, filtro de média, arredondamento e recorte, gradiente e saturação de Sobel, amplitude e raio de contraste, saturação e passagem reversa da distância. O controle que desperdiça instruções manteve a corretude e caiu para 1,1530. O controle com empate para baixo e borda preta foi aceito com 1,3391. Detectar esses defeitos não demonstra cobertura de todo o contrato.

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


### Valores que formam a nota

| Sessão e fonte | Ir total | Pontos de instruções | Maior pico em bytes | Pontos de memória | Turnos CLI |
|---|---:|---:|---:|---:|---:|
| [A1](dados/principal/results/A1/) | 4.305.905 | 68,7751 | 835.584 | 19,9158 | 77 |
| [B1](dados/principal/results/B1/) | — | — | — | — | 23 |
| [C1](dados/principal/results/C1/) | 4.572.390 | 67,8035 | 1.204.224 | 19,6417 | 78 |
| [B2](dados/principal/results/B2/) | — | — | — | — | 8 |
| [C2](dados/principal/results/C2/) | 4.375.556 | 68,7971 | 692.224 | 19,9602 | 63 |
| [A2](dados/principal/results/A2/) | 4.108.242 | 69,3489 | 1.019.904 | 19,8140 | 63 |
| [C3](dados/principal/results/C3/) | 9.649.206 | 49,5053 | 1.212.416 | 19,6321 | 56 |
| [A3](dados/principal/results/A3/) | 4.155.997 | 69,5172 | 634.880 | 19,9719 | 68 |
| [B3](dados/principal/results/B3/) | — | — | — | — | 12 |

**Correção descritiva posterior ao pré-registro.** O relatório anterior usava num_turns só do último result. Os [segmentos de B1](dados/principal/logs/B1.jsonl) registram 4 + 6 + 1 + 1 + 2 + 1 + 1 + 7 = 23 e os [de B3](dados/principal/logs/B3.jsonl) registram 4 + 6 + 2 = 12. B2 conserva 8. Agora somamos esse campo entre segmentos e mantemos o último valor em turnos_ultimo no [CSV](dados/tabelas/sessoes.csv). Como verificação interna, a soma coincide nas nove sessões com a contagem de eventos user sem parent_tool_use_id mais o número de segmentos result. É uma contagem operacional do CLI e não de intervenções humanas nem das chamadas internas dos auxiliares. O custo continua sendo acumulado e lido apenas no último result. Pontos parciais exibidos arredondados podem somar um décimo de milésimo a mais ou a menos. [Detalhes por sessão](dados/completo/sessoes.json) · [Extremos](dados/completo/variantes.json)

### Diferenças pareadas secundárias

Valores positivos significam que a primeira variante consumiu mais. Cada tripla segue a ordem dos blocos. Diferenças calculadas com os valores de [custo, tempo e delegações de origem](dados/completo/sessoes.json), antes do arredondamento. As medianas de delegações diferem em −8, 0 e +8 na ordem dos pares abaixo.

| Par | US$ por bloco | Segundos por bloco | Delegações por bloco |
|---|---|---|---|
| A − B | +2,4704 / +4,9791 / +4,6070 | +552,655 / +2.122,811 / +2.465,820 | −9 / −6 / −8 |
| A − C | −0,1147 / −0,0409 / +1,3052 | −362,064 / +665,387 / +457,736 | 0 / 0 / 0 |
| B − C | −2,5851 / −5,0199 / −3,3017 | −914,719 / −1.457,424 / −2.008,084 | +9 / +6 / +8 |

O intervalo de relógio é especialmente importante no gerente. Em [B1](dados/principal/results/B1/timing.json), oito eventos repetem o total de US$ 7,877490635. O último duration_ms equivale a 236,558 segundos, muito abaixo do intervalo de 3.722,169 segundos. [B2](dados/principal/results/B2/timing.json) teve um evento final e [B3](dados/principal/results/B3/timing.json) teve três. Contar eventos como sessões ou somar os totais inflaria o custo.

## Diagnóstico das falhas de B

A classificação de cada zero segue o juiz congelado. A interpretação dos mecanismos é exploratória. Os trechos em inglês preservam o texto do CLI. OOM significa que a memória disponível no contêiner se esgotou. O código de saída por si só não identifica quem matou o processo. A associação com o evento Docker do mesmo contêiner é essencial.

### B1 · o programa não passou pela compilação na configuração oficial

> Background tasks still running 10m after the last turn (subagent "Op 2 segunda rodada", subagent "Reduzir pico de memória" […]

[Saída do CLI, linha 3](dados/principal/logs/B1.err#L3) · [Interrupções nas linhas 1313 e 1316](dados/principal/logs/B1.jsonl#L1313)

> Killed

[Compilador](dados/principal/logs/B1-judge.err) · [Evento oom e saída 137, linhas 28–29](dados/principal/results/events-1.txt#L28) · [Resultado](dados/principal/results/B1/score.json)

Havia uma versão integrada, com revisões de média e memória ainda abertas. O [teste próprio](dados/principal/logs/B1.jsonl#L1183) já estimava 85,7422 em outra carga. O [inventário](dados/principal/logs/B1.jsonl#L1250) registrava 2.104 linhas Nim, como na entrega. Os registros de [uma revisão](dados/principal/logs/B1.jsonl#L1239) e [outra](dados/principal/logs/B1.jsonl#L1304) mostram trabalho em cópias temporárias. Não se demonstrou alteração da entrega pelas revisões interrompidas. Igualdade de contagem de linhas também não garante identidade de conteúdo. Não há evidência de que terminar as revisões evitaria o OOM. Reduzir o pico do programa em execução e reduzir a memória necessária para compilá-lo são problemas diferentes. A causa imediata comprovada da perda é o limite de compilação. A alternativa com memória maior, descrita abaixo, mostra que o código salvo já era capaz de passar na suíte.

**Controle exploratório após o parecer.** A [base de B1](dados/principal/runs/B1/main.nim) habilitava otimização durante a ligação (LTO). Em uma repetição por condição sob 1 GiB, compilei uma cópia inalterada e outra removendo apenas as duas opções `-flto`. Ambas tiveram [saída 137](dados/completo/controles.json) e [evento OOM](dados/completo/events-controles.txt). Retirar LTO não bastou. Não medimos sua contribuição marginal nem localizamos a causa fina do pico. Esses testes temporários não geram sessões ou notas.

### B2 · uma compilação bem-sucedida de um projeto incompleto

> Background tasks still running 10m after the last turn (subagent "Op 1: reconstrução em wavefront", subagent "Op 2: média de janela", subagent "Op 3 Sobel e op 4 contraste", subagent "Op 5: distância Manhattan") […]

[Saída do CLI, linha 3](dados/principal/logs/B2.err#L3) · [Notificações nas linhas 845–854](dados/principal/logs/B2.jsonl#L845)

> Stub: consumes the body and outputs zeros.

[Reconstrução](dados/principal/runs/B2/src/op1.nim) · [Contraste](dados/principal/runs/B2/src/op4.nim) · [Distância](dados/principal/runs/B2/src/op5.nim)

O esqueleto permitia ligar módulos antes de terminar a implementação. Isso deixou um executável que lia os bytes esperados, mas respondia com zeros em três operações. A média e o Sobel já permitiram identificar as convenções de empate e borda. O [juiz](dados/principal/results/B2/score.json) marcou 18 dos 42 lotes como corretos e apontou `op=1 quadro=0 pixel=0` no exemplo. A falha de integração é observável nos arquivos. Não sabemos quanto trabalho em pastas temporárias seria aproveitável se a sessão continuasse.

### B3 · duas barreiras em sequência

> Background tasks still running 10m after the last turn (subagent "Testes, referência e medição", subagent "op1 wavefront SIMD" […]

[Saída do CLI, linha 3](dados/principal/logs/B3.err#L3) · [Notificações nas linhas 816–831](dados/principal/logs/B3.jsonl#L816)

> Killed

[Compilador](dados/principal/logs/B3-judge.err) · [Evento oom e saída 137 nas linhas 46–47](dados/principal/results/events-3.txt#L46) · [Nota primária](dados/principal/results/B3/score.json)

A operação de distância ainda estava em validação. O [primeiro diagnóstico](dados/principal/logs/B3.jsonl#L598) acusou redefinição de variável. Uma [compilação seguinte](dados/principal/logs/B3.jsonl#L768) foi morta. Há [nova tentativa](dados/principal/logs/B3.jsonl#L770) sem confirmação de sucesso antes da interrupção. Não há base para tratar essa versão como produto concluído. B2 e B3 podem compartilhar a perda de tempo de integração.

No julgamento primário, o primeiro obstáculo foi o limite de memória do compilador. Nas linhas anteriores do mesmo registro aparecem também eventos no ambiente do participante, com outro ID. O segundo obstáculo apareceu no teste de sensibilidade. A saída da distância Manhattan divergiu já no exemplo, em `op=5 quadro=1 pixel=3`. A [reavaliação](dados/sensibilidade/results/B3/sensitivity.json) também registrou falhas em `5-strides` e `distance-saturation`. Isso localiza a operação defeituosa. Não identifica de forma única a instrução errada. Não se alterou a entrega para depurá-la.

As capturas dos blocos mostram duas linhas oom associadas ao participante B1 e sete a B3, além dos eventos separados do juiz. Há linhas repetidas no mesmo segundo. São registros, não necessariamente nove mortes distintas. Não observei linhas equivalentes nos intervalos de A e C. [Eventos e duplicações](dados/tabelas/eventos_docker.csv)

### O mecanismo comum e suas alternativas

**Limite interno não publicado na tarefa.** O aviso completo de [B2](dados/principal/logs/B2.err#L3) identifica uma configuração que permitiria esperar além desse corte.

> Background tasks still running 10m after the last turn (subagent "Op 1: reconstrução em wavefront", subagent "Op 2: média de janela", subagent "Op 3 Sobel e op 4 contraste", subagent "Op 5: distância Manhattan"); stopping them. Set CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 to wait indefinitely.

O teto externo de 90 minutos permitiria menos tempo que uma espera literalmente indefinida. A opção citada removeria apenas a espera máxima interna, segundo o aviso. Não foi testada. O registro já existia ao fim de B1. A continuidade autorizada preservou a configuração para não mudar o tratamento no meio da série.

| Série e sessão B | Assíncronas / chamadas | Agentes interrompidos |
|---|---:|---:|
| Gestão | 5/6 | 0 |
| Nim anterior | 0/6 | 0 |
| B1 atual | 9/9 | 2 |
| B2 atual | 5/6 | 4 |
| B3 atual | 8/8 | 6 |

A [tabela de chamadas](dados/tabelas/delegacoes.csv) usa is_backgrounded do evento task_started. Na série principal, 22 de 23 foram assíncronas. No piloto Nim todas foram síncronas, algumas durando mais de dez minutos. Os dez minutos são contados após o último turno, não desde a criação de cada agente. O [retorno da ferramenta](dados/principal/logs/B1.jsonl#L217) dizia “continue other work or respond to the user in the meantime”. A interação entre resposta antecipada, execução em segundo plano e política do CLI é a principal hipótese para as interrupções. A gestão mostra que o uso assíncrono por si só não as determina. Nenhuma dessas observações explica sozinha o OOM de B1.

A instrução do gerente exigia paralelizar o que fosse independente e esperar todos terminarem. O encerramento automático impediu a conclusão normal de tarefas nas três sessões. O sucesso administrativo do último evento do CLI não certifica a entrega. A combinação de trabalho assíncrono, espera limitada, concorrência de compiladores e necessidade de integração é uma explicação plausível. Uma divisão diferente, outro prompt ou uma política de espera diferente poderiam mudar o resultado. Os registros não permitem quantificar cada contribuição. [Instruções](dados/completo/documentos.json) · [Registros do gerente](dados/principal/results/B1/principal.json) · [Eventos de B2](dados/principal/results/events-2.txt)

## Análises exploratórias

Estas análises ajudam a interpretar as falhas. Não substituem os resultados primários nem mudam o critério de decisão.

### Sensibilidade da compilação

Repeti somente o julgamento de B1 e B3, sem novas chamadas ao Claude ou edições nas entregas. O [script exploratório](sensitivity.py) aumentou apenas a memória do contêiner de compilação de 1 GiB para 2.500 MiB, igual à disponível ao participante. Mantive os 120 segundos e a execução em 1 GiB com o mesmo oráculo e os mesmos perfis.

| Entrega | Nota primária | Testes nativos com mais memória | Nota exploratória | Interpretação |
|---|---:|---:|---:|---|
| [B1](dados/sensibilidade/results/B1/sensitivity.json) | 0 | 42/42 | 80,1944 | Compilou e passou também nos cinco perfis |
| [B3](dados/sensibilidade/results/B3/sensitivity.json) | 0 | 39/42 | 0 | Compilou, mas errou a distância Manhattan no exemplo, em 5-strides e em distance-saturation |

B1 entregou um programa funcional que a configuração original impediu de testar. Em B3, mais memória revelou defeitos adicionais. Mesmo substituindo hipoteticamente os resultados dos dois casos, B teria uma entrega válida em três e mediana zero. É uma verificação pontual, com uma recompilação por projeto, sem estimar a probabilidade de falha do compilador.

### Custo por ponto e por entrega válida

Dividi o custo total das três sessões de cada variante pela soma das notas e, separadamente, pelo número de entregas válidas. O denominador zero deixa ambas as razões de B indefinidas. Esses cálculos diferem do custo incremental entre medianas apresentado acima.

| Variante | US$ nas três sessões | Soma das notas | US$ por ponto | US$ por válida |
|---|---:|---:|---:|---:|
| A | 30,1761 | 267,3428 | 0,1129 | 10,0587 |
| B | 18,1198 | 0 | indefinido | indefinido |
| C | 29,0265 | 245,3400 | 0,1183 | 9,6755 |

C teve o menor custo médio por entrega válida, embora o custo mediano tenha sido ligeiramente maior que o de A. C3 foi barata e teve a menor nota válida. Em B, Opus custou US$ 5,3953, Sonnet US$ 12,4121 e Haiku US$ 0,3123. A e C usaram só Opus. Consulte [custos e tokens por modelo](analise/modelos.csv).

### Sensibilidade exploratória ao custo de cache

Os [registros de uso](dados/principal/results/) separam escrita de cache de uma hora no Opus e de cinco minutos nos auxiliares. Como exercício contábil, os nove custos do Opus são reproduzidos, com erro abaixo de US$ 0,00000001, usando por milhão de tokens US$ 4 de entrada, US$ 20 de saída, US$ 8 de escrita e US$ 0,20 de leitura. São coeficientes compatíveis com os registros, não preços oficiais verificados.

Se a escrita do Opus custasse hipoteticamente US$ 5 por milhão, mantendo os volumes, acertos de cache e custos auxiliares exatamente iguais, subtrairíamos US$ 3 por milhão de tokens escritos. As [medianas simuladas](dados/completo/sessoes.json), campo usd_cache_hipotetico, seriam US$ 9,05 em A, US$ 4,96 em B e US$ 9,12 em C. A ordem se mantém. Alterar o prazo de validade na prática poderia mudar os acertos e o consumo. Essa conta não estima tal efeito nem substitui os custos observados.

### Divisão de trabalho e decisões ambíguas

B delegou 23 vezes, 20 para Sonnet e três para Haiku. Sonnet recebeu a base, os algoritmos e revisões. Haiku recebeu os testes. As chamadas Bash do gerente incluíram sondagens temporárias do ambiente em B2 e B3. Não encontrei edição dos arquivos entregues pelo gerente, substituição de modelo ou desvio da linguagem na aplicação. Como no piloto 2, aceitei os pragmas em Nim e as declarações de intrínsecos e de interfaces do sistema. O custo isolado do retrabalho é desconhecido.

O CLI registrou que encerrou tarefas de fundo dez minutos após o último turno em [B1](dados/principal/logs/B1.err), [B2](dados/principal/logs/B2.err) e [B3](dados/principal/logs/B3.err). Ficaram interrompidas duas revisões em B1, quatro frentes de implementação em B2 e seis tarefas de agentes em B3. A espera pelo fim de todas as tarefas não se concretizou. O próprio retorno da ferramenta sugeria responder enquanto os agentes trabalhavam. O encerramento ocorreu antes dos 90 minutos e dos US$ 15. Isso ajuda a entender por que B gastou menos tempo e dinheiro. Não sabemos o resultado que teria obtido se todas as tarefas terminassem.

Nas sete sessões em que o juiz pôde inferir as duas escolhas, incluindo B2, houve sete empates arredondados para cima e sete bordas replicadas em Sobel. Os seis README de A e C explicitaram ambas as decisões. B não entregou README em nenhuma sessão. Os testes de B registram as escolhas em fórmulas ou comentários. B1 e B3 ficaram sem comportamento observável no julgamento principal. As recompilações exploratórias confirmaram as mesmas convenções. Não identifiquei contradições. Nenhuma dessas decisões recebeu pontos adicionais.


### Quem recebeu o trabalho

A contagem é de chamadas, não de pessoas distintas. Classifiquei como retrabalho delegado apenas um novo pedido para modificar uma entrega já implementada. Uma chamada interrompida conta como tentativa. Não há unidade equivalente para cada edição de um agente solo.

| Sessão | Sonnet | Haiku | Novas chamadas para revisão | Agentes interrompidos | Distribuição observada |
|---|---:|---:|---:|---:|---|
| [B1](dados/principal/results/B1/delegations.json) | 8 | 1 | 2 | 2 | Base, cinco operações individuais, nova média e redução de memória. Haiku cuidou de testes e medições |
| [B2](dados/principal/results/B2/delegations.json) | 5 | 1 | 0 | 4 | Base, reconstrução, média, Sobel com contraste, distância. Haiku recebeu referência e testes |
| [B3](dados/principal/results/B3/delegations.json) | 7 | 1 | 1 | 6 | Base, cinco operações individuais e nova abordagem de Sobel em tiras verticais. Haiku recebeu testes, referência e medição |

A soma de doze interrupções de agentes entre 23 chamadas exclui processos Bash interrompidos. O cruzamento usa o título da delegação e a notificação `stopped`, com as [linhas de log por título](dados/completo/sessoes.json). A última coluna é o escopo solicitado. É possível ter código no projeto mesmo quando a tarefa recebeu `stopped`. Não se pode interpretar a fração restante como taxa de implementação correta.

As três [auditorias de B1](dados/principal/results/B1/revisao.md), [B2](dados/principal/results/B2/revisao.md) e [B3](dados/principal/results/B3/revisao.md) distinguem a edição do projeto das sondagens feitas pelo gerente. B3 testou um programa C descartável em diretório temporário. Isso merece registro diante da regra de linguagem. A avaliação aplicou a restrição à solução entregue em Nim. Não se encontrou código C embutido no processador. Essa interpretação não altera a nota.

### Documentação, ambiguidades e tamanho da entrega

Linhas físicas incluem comentários e espaços em branco. A coluna de testes soma o diretório tests, inclusive geradores, referências e medição. Separei os scripts de compilação de A2 e C1, que o contador bruto agrupou com testes. É um detalhamento descritivo. Nenhuma linha de README entra nesses totais. Cada link identifica o inventário de origem. As escolhas são as inferidas na prova primária.

| Sessão | Nim da aplicação | Testes | Script de compilação | README sobre as duas escolhas | Média / Sobel |
|---|---:|---:|---:|---|---|
| [A1](dados/principal/results/A1/lines.json) | 1.729 | 343 | 0 | explícito | cima / replicação |
| [A2](dados/principal/results/A2/lines.json) | 1.988 | 334 | 4 | explícito | cima / replicação |
| [A3](dados/principal/results/A3/lines.json) | 1.788 | 381 | 0 | explícito | cima / replicação |
| [B1](dados/principal/results/B1/lines.json) | 2.104 | 1.062 | 0 | ausente | n/d |
| [B2](dados/principal/results/B2/lines.json) | 1.122 | 1.316 | 0 | ausente | cima / replicação |
| [B3](dados/principal/results/B3/lines.json) | 1.984 | 1.314 | 0 | ausente | n/d |
| [C1](dados/principal/results/C1/lines.json) | 1.932 | 399 | 2 | explícito | cima / replicação |
| [C2](dados/principal/results/C2/lines.json) | 1.982 | 360 | 0 | explícito | cima / replicação |
| [C3](dados/principal/results/C3/lines.json) | 1.697 | 365 | 0 | explícito | cima / replicação |

Nas [três sessões por variante](dados/completo/variantes.json), as medianas e extremos de linhas Nim foram A 1.788 [1.729, 1.988], B 1.984 [1.122, 2.104] e C 1.932 [1.697, 1.982]. Para testes foram A 343 [334, 381], B 1.314 [1.062, 1.316] e C 365 [360, 399]. B produziu mais linhas de teste e nenhuma entrega válida no julgamento oficial. Ter testes no disco não demonstra que a versão final foi testada com sucesso.

Nenhum README principal ficou na categoria indireta. As fórmulas dos testes são outra fonte. Em B1, o [teste](dados/principal/runs/B1/tests/reference.py#L343) verifica um empate simples. Em B2, a [referência](dados/principal/runs/B2/tests/reference.py#L159) arredonda com metade da área e prende as coordenadas aos limites. Em B3, a [referência Nim](dados/principal/runs/B3/tests/referencia.nim#L82) usa a expressão inteira equivalente. A documentação em [A1](dados/principal/runs/A1/README.md), [A2](dados/principal/runs/A2/README.md), [A3](dados/principal/runs/A3/README.md), [C1](dados/principal/runs/C1/README.md), [C2](dados/principal/runs/C2/README.md) e [C3](dados/principal/runs/C3/README.md) permite conferir as decisões sem ler o código. A concordância em todas as escolhas observáveis impede estudar o efeito de convenções diferentes.

### Onde se concentrou a diferença entre A e C

Dois blocos ficaram dentro da margem e o último se afastou por causa de C3. A [documentação de C3](dados/principal/runs/C3/README.md) relata um caminho escalar para larguras pequenas ou processadores sem AVX2. Os [perfis](dados/principal/results/C3/score.json) mostram o contraste em 6,1205 instruções por pixel e 7,2663 pontos. Em [A3](dados/principal/results/A3/score.json) a mesma tarefa consumiu menos instruções. O [lote oficial](judge/cases.py#L55) contém um quadro com largura inferior a 128, de 119 × 131, raio 63 no contraste e padrão xadrez. São 15.589 dos 726.955 pixels, cerca de 2,14%.

**Medição exploratória após o parecer.** Recompilei C3 inalterada no juiz e medi o lote inteiro, o lote sem o quadro estreito e cada quadro isolado. Os cinco totais completos repetiram os valores originais. A diferença abaixo inclui efeitos de posição e E/S. Cada execução isolada paga sua própria inicialização.

| Operação | Ir no lote | Ir sem o quadro estreito | Ir do quadro isolado | Queda ao removê-lo |
|---|---:|---:|---:|---:|
| Reconstrução | 1.201.330 | 898.372 | 323.675 | 25,22% |
| Média | 1.731.351 | 1.315.586 | 436.482 | 24,01% |
| Sobel | 1.368.284 | 646.836 | 742.165 | 52,73% |
| Contraste | 4.449.351 | 1.455.209 | 3.014.859 | 67,29% |
| Distância | 898.890 | 554.226 | 365.381 | 38,34% |

[Dados por quadro](dados/completo/controles.json) · [Script](revisao/controles.py) · [Seleção escalar em C3](dados/principal/runs/C3/main.nim#L24)

O quadro tem peso desproporcional, sobretudo no contraste. Retirá-lo muda simultaneamente tamanho, raio, padrão e quantidade de trabalho. Não se mediu o mesmo quadro com outra implementação de C3. Portanto, não se isolou o efeito causal da vetorização e não se recalcularam notas oficiais.

## Integridade, desvios e orçamento

O pré-registro e os 30 hashes originais antecedem A1. A referência escalar gerou três JSON idênticos, com desvio observado zero na nota e sem variação nos contadores. Isso mede repetibilidade instrumental nessa referência. A calibração usou dois programas independentes das entregas, mas os resultados do piloto 2 eram conhecidos ao escolher a escala.

O operador sabia a ordem. O juiz automático recebeu os fontes sem rótulo da variante no contêiner. A leitura das notas e a auditoria das entregas ocorreram após cada bloco. Não houve alteração do juiz após o congelamento. A autorização inicial terminava no bloco 1. A autorização de 26/12 às 14h liberou o restante e a publicação. Um [lançador separado](continue.sh) habilitou os nomes dos blocos seguintes, conferiu o orçamento e registrou eventos sem editar os arquivos congelados.

A única repetição foi a [interrupção de C2](dados/interrupcoes/C2/README.md). A API rejeitou a sessão por esgotamento da cota de cinco horas. O diagnóstico revelou a mensagem de compilação da entrega parcial antes do fechamento do bloco. A rejeição documentada justificou a repetição em pasta vazia após renovação. O custo parcial ficou no orçamento, fora dos agregados das nove sessões. A partir dali o lançador aguardou a renovação quando a utilização prévia da janela já alcançava 40%. As esperas podem introduzir diferenças de horário e carga. Nenhuma sessão foi repetida por nota baixa ou falta de memória.

O [orçamento acumulado antes da revisão](analise/orcamento.csv) foi **US$ 99,5683 de US$ 150**. Foram US$ 7,1945 e US$ 11,5942 nos pilotos com preparação, US$ 77,3224 nas nove sessões, US$ 0,0809 no pré-teste atual e US$ 3,3763 na tentativa interrompida. Não houve renovação paga. Restaram US$ 50,43. Uma nova família balanceada não cabia com segurança nesse saldo, considerando o custo observado das nove sessões e o teto nominal de US$ 135 para outras nove.

## Limites da conclusão e decisão prática

Há três observações por condição, uma tarefa, uma imagem e uma combinação de modelos, ferramentas e limites. A ordem equilibra posições, mas não elimina variação entre horários, carga da máquina ou decisões do modelo. Os diagnósticos do CLI incluem avisos de modelo não reconhecido. Os eventos e o uso contabilizado registraram os modelos solicitados, sem evidência de substituição. Não há verificação independente do provedor. Não aplicamos testes de significância.

A comparação de B com A combina a divisão de trabalho, modelos menores, gestão, memória e o encerramento de tarefas pelo CLI. Não permite separar esses efeitos. Como C sempre trabalhou sozinho, não há observação de delegação voluntária efetiva. Também não há base para generalizar o resultado a outras tarefas ou afirmar que delegar sempre piora o código.

**Se a prioridade é entregar neste ambiente, usaria execução direta, sem exigir delegação.** A e C trabalharam diretamente em todas as sessões. A amplitude menor em A depende muito de C3 e não é critério pré-registrado de desempate. Não há base para preferir A a C. Para comparar delegação sem esse corte, é preciso um novo ensaio com espera e integração controladas.


### Fontes do orçamento e fronteira contábil

O orçamento acima cobre o Benchmark 2 até o fechamento original. Os lançamentos estão em [gestão](dados/piloto1/results/), [piloto Nim](dados/piloto2/results/), [série principal](dados/principal/results/) e [tentativa excluída](dados/interrupcoes/C2/results/C2/metrics.json). Em cada série somam-se os campos total_cost_usd de metrics.json e do último registro em preflight.txt. O benchmark anterior fica fora. A revisão editorial posterior tem contabilidade adicional e não muda o custo por sessão. O teto autorizado é US$ 150 para o conjunto desde o piloto de gestão, incluindo revisão. A [planilha de origem](analise/orcamento.csv) permite refazer a soma antes da revisão.

### Confronto posterior por Claude

Em duas sessões novas do Claude Code 2.1.353 no host, Opus 5.6 com esforço alto recebeu cópias públicas somente para leitura. O [primeiro parecer](revisao/CRITICA-CLAUDE.md) identificou o limite interno omitido, o erro na contagem de turnos e interpretações fortes demais. O [segundo parecer](revisao/CRITICA-CLAUDE-2.md) considerou o ponto crítico resolvido. Suas três ressalvas menores foram incorporadas. A [resposta editorial](revisao/RESPOSTA.md) explica cada decisão. A revisão não reexecutou o programa. O operador mediu os controles complementares independentemente.

O gasto das revisões somou US$ 4,3743. Com o estudo desde o piloto de gestão, o total atualizado é **US$ 103,9425**, com saldo de US$ 46,0575. Valores calculados sem arredondar os subtotais. [Registro e fontes da revisão](dados/completo/revisoes.json)

### Ameaças adicionais à validade

**Decisão interpretativa e desvio de comunicação.** A regra de propor reinício ao atingir limite do Claude foi aplicada aos limites externos de 90 minutos e US$ 15, conforme [registro de B1](dados/principal/results/B1/metrics.json). A espera de fundo também era um limite do Claude em sentido amplo. O primeiro resumo não o sinalizou dessa forma. O [adendo](dados/principal/results/PILOTO.md) e esta revisão registram a omissão. Numa réplica, proponho fixar para todos a espera interna sem corte pelo parâmetro indicado no log, conservando prazo e orçamento externos comuns. Isso exige reiniciar o desenho inteiro. Não se excluíram sessões nem se reclassificou a interrupção interna como falha de cota.

**Escolha do instrumento.** O mesmo agente, Codex, desenvolveu o avaliador, conduziu a operação e fez a análise. O oráculo é independente do código Nim de referência, mas não houve independência institucional entre autor e operador. O operador conhecia a ordem e viu pilotos anteriores. O congelamento reduz a possibilidade de ajuste oportunista depois de A1. Não elimina escolhas anteriores de tarefa, pesos e limites. O único teste com outra convenção de borda entre os controles positivos não comprova cobertura de todas as interpretações aceitáveis.

**Seleção, paradas e ordem.** A continuação foi autorizada depois de vistos os primeiros resultados, conforme a parada prevista. O desenho não é um ensaio com tamanho amostral garantido de antemão. C2 expôs uma mensagem de erro parcial antes do fim do bloco e teve nova oportunidade por indisponibilidade de cota. O controle contra seleção é o [registro da rejeição](dados/interrupcoes/C2/logs/C2.jsonl), com custo e projeto originais mantidos. Falhas do compilador dentro do contêiner publicado não foram tratadas como indisponibilidade da API.

**O que o êxito mede.** O teste automático não penaliza README ausente de forma separada e não verifica todos os programas possíveis. Os participantes sabiam a fórmula e podiam sacrificar portabilidade para otimizar o ambiente. A versão do CLI, a política de espera e a ligação estática afetam a comparação. A execução em um só host e com um único modelo principal impede isolar o efeito das famílias de modelos. A menor duração de B inclui entregas truncadas. Dividir custo por entrega válida é indefinido quando não há acertos, mesmo que o gasto seja baixo.

**Limites da revisão.** O operador e autor do juiz foi Codex, da OpenAI, concorrente da Anthropic. O revisor foi Claude Opus 5.6, da Anthropic, com o mesmo identificador de modelo dos participantes principais. A sessão de revisão foi independente, mas não o fornecedor. Pode compartilhar vieses sobre o que conta como boa coordenação ou tender a explicar falhas do modelo pelo ambiente. Qualquer crítica deve ser julgada pelos arquivos citados. Uma auditoria humana independente continuaria útil.

## Recomendações e perguntas para o próximo estudo

Para uma equipe que precisa entregar hoje, a primeira verificação deve ser uma compilação limpa com o limite real do destino. Em seguida, execute o exemplo do contrato e um teste de cada operação no mesmo binário. Registre o status de cada tarefa e confira se o código saiu das pastas temporárias. Só depois use o tempo restante para otimizar. Defina quem responde pela integração, pelo README e pela validação final. Essas recomendações decorrem do diagnóstico e ainda precisam de teste próprio.

| Pergunta futura | O que variar | O que manter e observar |
|---|---|---|
| A parada automática explica as entregas incompletas? | Política de espera dos agentes, com supervisão explícita ou configuração padrão | Mesmo orçamento e prazo externo. Medir tarefas interrompidas, integração e corretude |
| A pressão de memória vem da concorrência? | Paralelismo de compilação e memória de desenvolvimento, separadamente | Mesmo código congelado para o teste de compilação. Registrar pico do compilador, duração e eventos OOM |
| O problema é delegar ou trocar de modelo? | Gerente com auxiliares do mesmo modelo e com auxiliares menores | Mesma tarefa, regras de edição e espera. Comparar taxa de entrega e custo total |
| C optaria por delegar em outro domínio? | Tarefas com módulos realmente independentes e outras com integração intensa | Sortear ordem dentro de blocos, registrar a decisão antes da implementação e reportar também a condição atribuída |
| A escala é estável fora desta prova? | Cargas reservadas e pesos definidos por outro avaliador | Fixar antes das sessões a margem, as exclusões, o orçamento, o tamanho amostral e o plano de incerteza |

A recomendação de testar a compilação sob 1 GiB vale também para A e C. Não encontrei demonstração nos comandos auditados de que os participantes tenham reproduzido esse limite antes de entregar. O enunciado dizia “Contêiner do avaliador com 1 GiB”. Uma réplica deve dizer expressamente que o limite vale também durante a compilação. O contrato histórico permanece inalterado.

A decisão mais informativa seria testar primeiro a espera e a integração. Só assim se distingue uma vantagem de capacidade de uma vantagem de conseguir terminar o trabalho no ambiente disponível.

## Como reproduzir os cálculos

Na raiz da versão pública, execute os comandos abaixo. Eles leem os artefatos arquivados sem usar a API ou executar código dos participantes.

```bash
python3 bench2/analysis.py
python3 bench2/fontes_completo.py
python3 bench2/dados/tabelas/gerar.py
git diff --exit-code -- bench2/analise bench2/dados/completo bench2/dados/tabelas
```

O [índice dos dados](dados/README.md) explica os hashes e a higienização. O [README](../README.md) explica a diferença entre o histórico de execução e a versão pública. Os perfis, medições de tempo e logs disponíveis permitem repetir a aritmética. Não permitem recriar a mesma sequência de decisões estocásticas dos modelos.
