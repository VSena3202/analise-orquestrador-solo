# Opus solo ou orquestrando sub agentes?

**O Opus solo venceu neste experimento.** As seis implementações de um chat com LLM receberam 95/100. Com a mesma nota, o Opus solo teve custo mediano 20,81% menor e levou 61,90% menos tempo.

| Mediana de três rodadas | Opus solo | Opus com Sonnet e Haiku |
|---|---:|---:|
| Nota | 95/100 | 95/100 |
| Custo estimado pelo Claude Code | US$ 0,9989 | US$ 1,2613 |
| Tempo | 5 min 29 s | 14 min 24 s |

[Relatório por rodada](bench/results/RELATORIO.md) · [Protocolo](agent.md) · [Tarefa comum](bench/TASK.md) · [Avaliador](bench/judge/score.py)

## Desenho do experimento

O Claude Code CLI 2.1.356 executou seis rodadas sequenciais. Na variante A, Opus 5.6 com esforço médio trabalhou sozinho. Na B, o mesmo modelo planejou e validou as entregas de Sonnet 5.6 e Haiku 5.5. O Codex coordenou o experimento e aplicou o avaliador. O DeepSeek serviu como LLM do aplicativo.

| Ordem | Projeto | Nota | Custo estimado | Tempo |
|---|---|---:|---:|---:|
| 1 | [A1](bench/runs/A1/) | 95 | US$ 1,00 | 5 min 43 s |
| 2 | [B1](bench/runs/B1/) | 95 | US$ 1,34 | 14 min 24 s |
| 3 | [B2](bench/runs/B2/) | 95 | US$ 1,24 | 10 min |
| 4 | [A2](bench/runs/A2/) | 95 | US$ 1,01 | 5 min 29 s |
| 5 | [A3](bench/runs/A3/) | 95 | US$ 0,93 | 5 min 17 s |
| 6 | [B3](bench/runs/B3/) | 95 | US$ 1,26 | 14 min 26 s |

O critério definido antes das rodadas exigia economia mínima de 20% em caso de empate. A margem sobre esse limite foi de apenas 0,81 ponto percentual. Três rodadas por variante e uma única tarefa limitam a generalização.

## Por que as seis rodadas chegaram a 95?

O avaliador deu **75 pontos nos 25 testes ocultos** e mais **20 pela conversa real, mypy, testes próprios e cobertura** em todas as rodadas. Os 5 pontos do Ruff eram indivisíveis. Uma única ocorrência tinha o mesmo efeito na nota que três.

Para investigar a diferença entre os logs e a nota, repeti a verificação com o Ruff 0.17.8, sem cache, sobre a mesma lista de arquivos Python de cada entrega. Com a configuração de cada projeto, as seis passaram. Ao acrescentar `--isolated`, como faz o [avaliador](bench/judge/score.py), as seis falharam. A coluna de diagnósticos abaixo vem dessa repetição. As notas originais foram preservadas.

| Rodada | Diagnósticos com `--isolated` | Testes próprios na primeira execução → após ajustes | Tokens de saída | Tokens lidos do cache |
|---|---|---:|---:|---:|
| [A1](bench/results/A1/) | BLE001, RUF100 | 35/36 → 36/36 | 29.158 | 311.249 |
| [B1](bench/results/B1/) | BLE001, RUF100, TRY004 | 44/45 → 45/45 | 105.103 | 877.805 |
| [B2](bench/results/B2/) | BLE001 | 36/38 → 38/38 | 95.513 | 892.066 |
| [A2](bench/results/A2/) | RUF100 | 28/29 → 29/29 | 27.842 | 433.861 |
| [A3](bench/results/A3/) | RUF100, RUF015 | 24/25 → 25/25 | 27.824 | 252.643 |
| [B3](bench/results/B3/) | BLE001 | 44/45 → 45/45 | 182.229 | 1.995.259 |

Cada projeto definiu seus próprios testes. As frações mostram a evolução dentro de uma rodada. Só a suíte externa foi comum às seis entregas. O empate mostra que a régua adotada não distinguiu as soluções além desses critérios.

## O que aconteceu em cada rodada

A análise cruza os seis logs do Claude Code com as notas e o consumo por modelo. Os arquivos de erro padrão estavam vazios, mas os resultados das ferramentas registraram falhas intermediárias. As durações de delegações vêm das notificações de conclusão e podem se sobrepor. O tempo total foi medido do início ao fim do processo do Claude.

### A1 · A rodada solo mais demorada

**Registro.** A primeira suíte registrou uma falha de codificação Unicode no teste de validação de título e conteúdo. Depois dos ajustes, o Opus executou duas vezes os grupos de 16 e 20 testes com sucesso. Também houve uma falha de asserção na verificação da interface. O log registra 16 chamadas de ferramentas, contra 10 em A2 e 8 em A3.

**Interpretação.** As verificações repetidas são uma explicação plausível para os 14 segundos adicionais em relação a A2. A diferença é pequena e os registros não permitem atribuir esses segundos a uma única etapa.

### B1 · A validação do backend ocupou a maior parte da rodada

**Registro.** A primeira tarefa do Sonnet, que incluía backend, inicialização e testes, durou 641 dos 864 segundos da rodada. O teste de desconexão antes da resposta falhou repetidamente por tempo esgotado. Depois, o log registrou cinco execuções consecutivas com 45 testes aprovados. O gerente ainda delegou ao Sonnet uma verificação no navegador que durou 109 segundos.

**Interpretação.** A interface avançou em paralelo, mas a primeira entrega do Sonnet só terminou depois dos dois trabalhos iniciais do Haiku. A sequência de testes ajuda a explicar a duração de B1. O Sonnet também teve seu maior custo entre as três rodadas delegadas, US$ 0,6384.

### B2 · A delegação mais rápida

**Registro.** A primeira suíte teve falhas em desconexão e exclusão durante a geração. A execução seguinte aprovou os 38 testes. A tarefa inicial do Sonnet terminou em 313 segundos, contra 641 em B1. Na etapa posterior de verificação no Edge, uma execução completa da suíte caiu de 24,92 para 14,48 segundos. A última validação do gerente dividiu os testes em grupos de 24 e 14.

**Interpretação.** B1 e B2 tiveram quatro delegações cada. O que mais distingue as duas é quanto durou a primeira tarefa do Sonnet. A diferença de 328 segundos nessa tarefa supera a diferença de 264 segundos entre as rodadas, sinal de que outras etapas compensaram parte do ganho.

### A2 · Maior custo solo, apesar do tempo intermediário

**Registro.** Após uma falha de codificação Unicode na validação de texto, o Opus dividiu a suíte em grupos de 8, 12 e 9 testes. Todos passaram. A2 gerou 1.316 tokens de saída a menos que A1, mas leu 122.612 tokens a mais do cache e criou 1.707 a mais.

**Interpretação.** A maior movimentação de contexto é compatível com o custo ligeiramente superior ao de A1, cerca de US$ 0,012 a mais. O evento final informa o custo por modelo, sem discriminar quanto dessa diferença veio de cada categoria de token.

### A3 · Menor tempo e menor custo

**Registro.** Uma asserção falhou no teste de entrada inválida. A execução seguinte aprovou os 25 testes em 13,70 segundos. A3 teve o menor número de chamadas de ferramentas e os menores volumes de leitura e criação de cache entre as rodadas solo. A diferença de saída em relação a A2 foi de apenas 18 tokens.

**Interpretação.** Menos chamadas e menos contexto processado ajudam a explicar a economia em relação a A2. A suíte própria também era menor. Como o número de testes foi escolhido pelo participante, não dá para separar o efeito do tamanho da suíte do efeito da estratégia de execução.

### B3 · A etapa final do Haiku prolongou a rodada

**Registro.** A primeira suíte falhou na exclusão durante a geração. O Sonnet depois registrou seis execuções seguidas com 45 aprovações. Sua tarefa inicial levou 315 segundos, praticamente o mesmo que em B2. A última delegação, para validar a interface no Edge e revisar o README, ficou com o Haiku e durou 369 segundos. Em B2, a última delegação ao Sonnet, com escopo parcialmente diferente, durou 135 segundos.

**Interpretação.** A etapa final é a diferença mais visível entre os tempos de B2 e B3. Na rodada inteira, o Haiku respondeu por 77,7% dos tokens de saída e apenas 8,7% do custo. O volume de geração ajuda a entender como B3 levou quase o mesmo tempo que B1 e ainda custou menos. Os escopos diferentes impedem concluir qual modelo seria mais rápido na mesma subtarefa.

## Por que o custo favoreceu o Opus solo?

Somando as três rodadas de cada variante, a delegação reduziu o gasto com Opus de **US$ 2,9430 para US$ 2,1365**. A economia de US$ 0,8065 cobriu menos da metade dos US$ 1,7088 gastos com Sonnet e Haiku. O saldo foi de **US$ 0,9023 a mais** para B. Esses totais explicam a composição do gasto. O veredito usa as medianas previstas no protocolo.

A conclusão é sensível ao limite escolhido. Com a mediana de B fixa em US$ 1,26127, A podia custar até US$ 1,00901 para vencer pelo critério de economia. A mediana observada foi US$ 0,99886, uma folga de cerca de **um centavo de dólar**. Uma repetição com tarefas mais independentes e mais rodadas ajudaria a testar se a vantagem se mantém.

## Como conferir

Os arquivos `score.json` trazem os pontos por teste. Os arquivos `meta.json` contêm os custos e tokens por modelo extraídos do evento final. Os registros `audit.json` resumem as ferramentas e delegações. O campo `review` indica linhas selecionadas para revisão manual. Os logs originais e os dados privados de cota ficaram fora desta publicação.

A referência marcou 100 em três execuções. Cinco versões com falhas intencionais perderam pontos nos testes esperados. Os testes ficaram ocultos durante o benchmark e agora estão públicos. Todos os projetos passaram nos 25 testes de caixa-preta e perderam cinco pontos na verificação independente do Ruff.

Para verificar os arquivos congelados, execute na raiz com Git Bash.

```bash
sha256sum -c bench/results/judge.sha256
```

## Reavaliar uma implementação

Use uma cópia descartável em Windows com Git Bash, Edge e Python 3.12. O avaliador executa scripts e testes do projeto e usa uma chave real de DeepSeek na etapa de conversa. Revise o código em um ambiente isolado e forneça `DEEPSEEK_API_KEY` por um mecanismo seguro de variáveis de ambiente. Essa etapa pode gerar cobrança e substituir o arquivo de pontuação na cópia de trabalho.

```bash
py -3.12 -m venv .venv
.venv/Scripts/python.exe -m pip install -r bench/results/requirements.lock
bash bench/judge/score.sh bench/runs/A1
```

Para uma nova competição, siga o [protocolo](agent.md) em um espaço separado com pastas de rodada vazias. Preserve os resultados originais e mantenha o avaliador e as outras soluções fora do alcance dos participantes. O executor usado no experimento pressupõe o ambiente local descrito no protocolo e um login válido no Claude Code.
