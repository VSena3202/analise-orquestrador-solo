# Opus direto e Opus delegando

A vence. A teve mediana de 95 pontos por US$ 0.9989 e B de 95 por US$ 1.2613. A economia de A foi de 20.81% e o tempo mediano caiu 61.90%.

## Rodadas

| Rodada | Nota | US$ | Tempo (s) | Entrada | Saída | Cache criado | Cache lido | Delegações | Retrabalhos | Ocorrências |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| A1 | 95 | 0.99886 | 343.19 | 16 | 29158 | 44173 | 311249 | 0 | n/d | — |
| B1 | 95 | 1.34295 | 864.08 | 76 | 105103 | 196820 | 877805 | 4 | 1 | — |
| B2 | 95 | 1.24107 | 600.09 | 76 | 95513 | 171890 | 892066 | 4 | 1 | — |
| A2 | 95 | 1.01073 | 329.2 | 20 | 27842 | 45880 | 433861 | 0 | n/d | — |
| A3 | 95 | 0.93336 | 316.95 | 14 | 27824 | 40787 | 252643 | 0 | n/d | — |
| B3 | 95 | 1.26127 | 865.92 | 102 | 182229 | 281864 | 1995259 | 4 | 1 | — |

## Comparação

| Variante | Métrica | Mediana | Mínimo | Máximo |
| --- | --- | --- | --- | --- |
| A | Nota | 95 | 95 | 95 |
| A | US$ | 0.99886 | 0.93336 | 1.01073 |
| A | Tempo (s) | 329.2 | 316.95 | 343.19 |
| B | Nota | 95 | 95 | 95 |
| B | US$ | 1.26127 | 1.24107 | 1.34295 |
| B | Tempo (s) | 864.08 | 600.09 | 865.92 |

## Custo por modelo, incluindo auxiliares

| Rodada | Modelo | US$ |
| --- | --- | --- |
| A1 | claude-opus-5-6 | 0.99886 |
| B1 | claude-opus-5-6 | 0.66703 |
| B1 | claude-sonnet-5-6 | 0.63838 |
| B1 | claude-haiku-5-5 | 0.03754 |
| B2 | claude-opus-5-6 | 0.68935 |
| B2 | claude-sonnet-5-6 | 0.5165 |
| B2 | claude-haiku-5-5 | 0.03522 |
| A2 | claude-opus-5-6 | 1.01073 |
| A3 | claude-opus-5-6 | 0.93336 |
| B3 | claude-opus-5-6 | 0.78011 |
| B3 | claude-sonnet-5-6 | 0.3715 |
| B3 | claude-haiku-5-5 | 0.10966 |

## Totais de B por modelo

| Modelo | US$ |
| --- | --- |
| claude-opus-5-6 | 2.13649 |
| claude-sonnet-5-6 | 1.52638 |
| claude-haiku-5-5 | 0.18242 |

## Testes perdidos

- **A1** — ruff
- **B1** — ruff
- **B2** — ruff
- **A2** — ruff
- **A3** — ruff
- **B3** — ruff

## Auditoria e limitações

O desenho prevê três rodadas por variante em uma única tarefa acoplada. Os custos são estimativas do Claude Code. A cota do plano é medida separadamente. Os dados ausentes aparecem como n/d.

Execução no Windows com Git Bash e auditoria de logs, sem contêiner. A interface foi verificada com Edge e seletores automáticos. Os logs só permitem identificar os acessos registrados.

### Como interpretar os números

Os tokens somam os campos de `modelUsage` do evento final, incluindo os subagentes. O custo de cada rodada vem de `total_cost_usd`. Os três testes mínimos do Claude custaram US$ 0,03445 à parte. O custo do DeepSeek não integra esse total.

Retrabalho conta uma delegação explicitamente destinada a corrigir uma entrega anterior. Validações adicionais não entram nessa contagem. O CLI não fornece uma contagem equivalente para as revisões internas do Opus solo.

Os logs mostram apenas Opus em A. Em B, Sonnet e Haiku receberam as tarefas de implementação. A revisão dos comandos do gerente não identificou edição do código. Não identifiquei acesso a outra rodada ou ao avaliador nos registros. Não houve repetição nem limite atingido.

A referência marcou 100 nas três avaliações. As cinco mutações perderam os pontos previstos. O Ruff foi executado com `--isolated`, ignorando a configuração dos participantes. O tempo medido vai do início ao fim do processo Claude e exclui a avaliação. A execução foi sequencial, com a mesma conta.

Os registros de validação e os hashes estão nesta pasta. Cada subpasta de rodada contém `score.json`, `audit.json` e `meta.json`.
