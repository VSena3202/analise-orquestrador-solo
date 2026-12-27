# Benchmark 2 · Trabalhar sozinho ou delegar?

Em nove sessões de programação Nim, o Opus 5.6 entregou três soluções válidas trabalhando sozinho e outras três quando pôde escolher. Nessa segunda condição, nunca delegou. Como gerente obrigatório de Sonnet e Haiku, registrou menor gasto até o encerramento, mas as três entregas falharam. Um limite interno de espera do CLI, ausente do protocolo, interrompeu tarefas nas três sessões. Não se demonstrou economia para concluir o trabalho.

| Estratégia | Entregas válidas | Nota mediana / 100 | Custo mediano | Tempo mediano |
|---|---:|---:|---:|---:|
| A · solo | 3/3 | 89,1629 | US$ 10,05 | 64min50s |
| B · gerente | 0/3 | 0 | US$ 5,17 | 27min46s |
| C · livre | 3/3 | 87,4453 | US$ 10,09 | 57min13s |

**A comparação entre A e C foi inconclusiva.** B2 ficou com três operações provisórias. B1 e B3 excederam a memória de compilação. Com mais memória, B1 passou e B3 errou pixels na operação de distância, que ainda estava em validação ao ser interrompida. O CLI interrompeu tarefas de fundo nas três sessões de B. Os resultados se aplicam à configuração testada.

- [Relatório completo, histórico e diagnóstico das falhas](bench2/RELATORIO-COMPLETO.md)
- [Crítica do Claude](bench2/revisao/CRITICA-CLAUDE.md), [segunda revisão](bench2/revisao/CRITICA-CLAUDE-2.md) e [respostas](bench2/revisao/RESPOSTA.md)
- [Relatório final e limitações](bench2/RELATORIO-FINAL.md)
- [Pré-registro](bench2/PREREGISTRO.md), [tarefa](bench2/TASK.md), [protocolo original](agent.md) e [validação do juiz](bench2/judge/VALIDACAO.md)
- [Dados por rodada, logs e hashes](bench2/dados/LEIAME-DADOS.md), [tabelas](bench2/analise/) e [histórico](CHANGELOG.md)

## Reprodução sem chamadas ao Claude

Com Python 3.11 ou posterior, execute na raiz do repositório

```bash
python3 bench2/analysis.py
python3 bench2/fontes_completo.py
python3 bench2/dados/tabelas/gerar.py
git diff --exit-code -- bench2/analise bench2/dados/completo bench2/dados/tabelas
```

Para repetir uma avaliação, use Docker Linux amd64, a imagem registrada em `bench2/dados/principal/results/judge.id` e uma CPU compatível com os intrínsecos das entregas. O script `bench2/docker/build.sh` depende do binário local Claude Code 2.1.353 com o hash previsto. Reconstruções com outro ID precisam de nova validação. O juiz não precisa de autenticação.

```bash
cd bench2
sha256sum -c freeze.sha256
test "$(docker image inspect --format '{{.Id}}' bench2-nim)" = "$(cat dados/principal/results/judge.id)"
judge/score.sh dados/principal/runs/A1
```

## Proveniência

O pré-registro local de 26/12/2026 foi congelado no commit `2a41786`. A cópia pública da tag `benchmark-2-piloto3-nim` corresponde a `ba30fc7`. Para preservar privacidade, a série pública usa identidade de Git sem endereço pessoal e substitui o caminho local do auxiliar de autenticação pela variável `BENCH_TOKEN_HELPER`. Somente três scripts operacionais e seus hashes no manifesto mudam por essa substituição. O [manifesto original](bench2/dados/principal/results/freeze.sha256) permanece nos dados. Os conteúdos do pré-registro, enunciado, prompts e juiz são os mesmos. Cada commit da exportação original registra o identificador local em `Original-local`.

Os pilotos exploratórios estão nas tags `benchmark-2` e `benchmark-2-piloto2-nim`. Os marcos seguintes são `benchmark-2-bloco-2`, `benchmark-2-bloco-3`, `benchmark-2-analise` e `benchmark-2-relatorio-final`. A pasta [bench](bench/) pertence ao experimento anterior.
