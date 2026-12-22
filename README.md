# Opus solo ou com subagentes?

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
