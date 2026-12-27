# Índice dos dados do estudo

[Relatório completo](../RELATORIO-COMPLETO.md) · [Resumo](../RELATORIO-FINAL.md) · [Origem, versões e higienização](README.md) · [Inventário arquivo por arquivo](tabelas/arquivos.md)

**Para reproduzir a análise principal**, filtre [sessoes.csv](tabelas/sessoes.csv) por `incluida=1`. Há nove observações. Para conferir o custo do Benchmark 2, inclua também os pilotos, a tentativa interrompida e os pré-testes. Não some as reavaliações como sessões. Não misture a revisão editorial nem o antigo benchmark de chat com o custo de produzir as nove soluções.

| Tabela | Unidade | Linhas de dados |
|---|---|---:|
| [sessoes.csv](tabelas/sessoes.csv) | Tentativa de participante, inclusive a interrompida e os seis antecedentes de chat | 22 |
| [delegacoes.csv](tabelas/delegacoes.csv) | Chamada de agente, inclusive as interrompidas | 47 |
| [operacoes.csv](tabelas/operacoes.csv) | Julgamento Nim × operação, inclusive casos sem perfil e reavaliações identificadas | 90 |
| [eventos_docker.csv](tabelas/eventos_docker.csv) | Linha de arquivo de eventos, com sobreposições preservadas | 225 |

Os CSVs são UTF-8, com vírgula entre campos, ponto decimal e primeira linha de nomes. **Campo vazio significa não aplicável ou indisponível.** Zero é uma medição ou um contador zero. Os IDs de sessão se repetem entre protocolos. Use a chave composta `serie, sessao, tentativa`. As fontes são os artefatos públicos com dados sensíveis removidos. Não execute código de participante no host.

## Acesso por sessão

Em cada linha, CLI abre o fluxo JSONL. Os avisos ficam no arquivo .err do participante e o diagnóstico de compilação no .err do juiz. A pasta de resultado inclui também exit e as anotações de auditoria quando disponíveis.

### Reinício principal

| Sessão | CLI | Avisos | Juiz | Nota e perfis | Uso | Tempo | Agentes | Principal | Linhas | Projeto |
|---|---|---|---|---|---|---|---|---|---|---|
| [A1](principal/results/A1/) | [CLI](principal/logs/A1.jsonl) | [err](principal/logs/A1.err) | [err](principal/logs/A1-judge.err) | [score](principal/results/A1/score.json) | [metrics](principal/results/A1/metrics.json) | [timing](principal/results/A1/timing.json) | [delegations](principal/results/A1/delegations.json) | [principal](principal/results/A1/principal.json) | [lines](principal/results/A1/lines.json) | [fontes](principal/runs/A1/) |
| [B1](principal/results/B1/) | [CLI](principal/logs/B1.jsonl) | [err](principal/logs/B1.err) | [err](principal/logs/B1-judge.err) | [score](principal/results/B1/score.json) | [metrics](principal/results/B1/metrics.json) | [timing](principal/results/B1/timing.json) | [delegations](principal/results/B1/delegations.json) | [principal](principal/results/B1/principal.json) | [lines](principal/results/B1/lines.json) | [fontes](principal/runs/B1/) |
| [C1](principal/results/C1/) | [CLI](principal/logs/C1.jsonl) | [err](principal/logs/C1.err) | [err](principal/logs/C1-judge.err) | [score](principal/results/C1/score.json) | [metrics](principal/results/C1/metrics.json) | [timing](principal/results/C1/timing.json) | [delegations](principal/results/C1/delegations.json) | [principal](principal/results/C1/principal.json) | [lines](principal/results/C1/lines.json) | [fontes](principal/runs/C1/) |
| [B2](principal/results/B2/) | [CLI](principal/logs/B2.jsonl) | [err](principal/logs/B2.err) | [err](principal/logs/B2-judge.err) | [score](principal/results/B2/score.json) | [metrics](principal/results/B2/metrics.json) | [timing](principal/results/B2/timing.json) | [delegations](principal/results/B2/delegations.json) | [principal](principal/results/B2/principal.json) | [lines](principal/results/B2/lines.json) | [fontes](principal/runs/B2/) |
| [C2](principal/results/C2/) | [CLI](principal/logs/C2.jsonl) | [err](principal/logs/C2.err) | [err](principal/logs/C2-judge.err) | [score](principal/results/C2/score.json) | [metrics](principal/results/C2/metrics.json) | [timing](principal/results/C2/timing.json) | [delegations](principal/results/C2/delegations.json) | [principal](principal/results/C2/principal.json) | [lines](principal/results/C2/lines.json) | [fontes](principal/runs/C2/) |
| [A2](principal/results/A2/) | [CLI](principal/logs/A2.jsonl) | [err](principal/logs/A2.err) | [err](principal/logs/A2-judge.err) | [score](principal/results/A2/score.json) | [metrics](principal/results/A2/metrics.json) | [timing](principal/results/A2/timing.json) | [delegations](principal/results/A2/delegations.json) | [principal](principal/results/A2/principal.json) | [lines](principal/results/A2/lines.json) | [fontes](principal/runs/A2/) |
| [C3](principal/results/C3/) | [CLI](principal/logs/C3.jsonl) | [err](principal/logs/C3.err) | [err](principal/logs/C3-judge.err) | [score](principal/results/C3/score.json) | [metrics](principal/results/C3/metrics.json) | [timing](principal/results/C3/timing.json) | [delegations](principal/results/C3/delegations.json) | [principal](principal/results/C3/principal.json) | [lines](principal/results/C3/lines.json) | [fontes](principal/runs/C3/) |
| [A3](principal/results/A3/) | [CLI](principal/logs/A3.jsonl) | [err](principal/logs/A3.err) | [err](principal/logs/A3-judge.err) | [score](principal/results/A3/score.json) | [metrics](principal/results/A3/metrics.json) | [timing](principal/results/A3/timing.json) | [delegations](principal/results/A3/delegations.json) | [principal](principal/results/A3/principal.json) | [lines](principal/results/A3/lines.json) | [fontes](principal/runs/A3/) |
| [B3](principal/results/B3/) | [CLI](principal/logs/B3.jsonl) | [err](principal/logs/B3.err) | [err](principal/logs/B3-judge.err) | [score](principal/results/B3/score.json) | [metrics](principal/results/B3/metrics.json) | [timing](principal/results/B3/timing.json) | [delegations](principal/results/B3/delegations.json) | [principal](principal/results/B3/principal.json) | [lines](principal/results/B3/lines.json) | [fontes](principal/runs/B3/) |

### Interrupção por cota, excluída

| Sessão | CLI | Avisos | Juiz | Nota e perfis | Uso | Tempo | Agentes | Principal | Linhas | Projeto |
|---|---|---|---|---|---|---|---|---|---|---|
| [C2](interrupcoes/C2/results/C2/) | [CLI](interrupcoes/C2/logs/C2.jsonl) | [err](interrupcoes/C2/logs/C2.err) | [err](interrupcoes/C2/logs/C2-judge.err) | [score](interrupcoes/C2/results/C2/score.json) | [metrics](interrupcoes/C2/results/C2/metrics.json) | [timing](interrupcoes/C2/results/C2/timing.json) | [delegations](interrupcoes/C2/results/C2/delegations.json) | [principal](interrupcoes/C2/results/C2/principal.json) | [lines](interrupcoes/C2/results/C2/lines.json) | [fontes](interrupcoes/C2/runs/C2/) |

### Piloto de gestão

| Sessão | CLI | Avisos | Juiz | Nota e perfis | Uso | Tempo | Agentes | Principal | Linhas | Projeto |
|---|---|---|---|---|---|---|---|---|---|---|
| [A1](piloto1/results/A1/) | [CLI](piloto1/logs/A1.jsonl) | [err](piloto1/logs/A1.err) | [err](piloto1/logs/A1-judge.err) | [score](piloto1/results/A1/score.json) | [metrics](piloto1/results/A1/metrics.json) | [timing](piloto1/results/A1/timing.json) | [delegations](piloto1/results/A1/delegations.json) | [principal](piloto1/results/A1/principal.json) | [lines](piloto1/results/A1/lines.json) | [fontes](piloto1/runs/A1/) |
| [B1](piloto1/results/B1/) | [CLI](piloto1/logs/B1.jsonl) | [err](piloto1/logs/B1.err) | [err](piloto1/logs/B1-judge.err) | [score](piloto1/results/B1/score.json) | [metrics](piloto1/results/B1/metrics.json) | [timing](piloto1/results/B1/timing.json) | [delegations](piloto1/results/B1/delegations.json) | [principal](piloto1/results/B1/principal.json) | [lines](piloto1/results/B1/lines.json) | [fontes](piloto1/runs/B1/) |
| [C1](piloto1/results/C1/) | [CLI](piloto1/logs/C1.jsonl) | [err](piloto1/logs/C1.err) | [err](piloto1/logs/C1-judge.err) | [score](piloto1/results/C1/score.json) | [metrics](piloto1/results/C1/metrics.json) | [timing](piloto1/results/C1/timing.json) | [delegations](piloto1/results/C1/delegations.json) | [principal](piloto1/results/C1/principal.json) | [lines](piloto1/results/C1/lines.json) | [fontes](piloto1/runs/C1/) |

### Piloto Nim

| Sessão | CLI | Avisos | Juiz | Nota e perfis | Uso | Tempo | Agentes | Principal | Linhas | Projeto |
|---|---|---|---|---|---|---|---|---|---|---|
| [A1](piloto2/results/A1/) | [CLI](piloto2/logs/A1.jsonl) | [err](piloto2/logs/A1.err) | [err](piloto2/logs/A1-judge.err) | [score](piloto2/results/A1/score.json) | [metrics](piloto2/results/A1/metrics.json) | [timing](piloto2/results/A1/timing.json) | [delegations](piloto2/results/A1/delegations.json) | [principal](piloto2/results/A1/principal.json) | [lines](piloto2/results/A1/lines.json) | [fontes](piloto2/runs/A1/) |
| [B1](piloto2/results/B1/) | [CLI](piloto2/logs/B1.jsonl) | [err](piloto2/logs/B1.err) | [err](piloto2/logs/B1-judge.err) | [score](piloto2/results/B1/score.json) | [metrics](piloto2/results/B1/metrics.json) | [timing](piloto2/results/B1/timing.json) | [delegations](piloto2/results/B1/delegations.json) | [principal](piloto2/results/B1/principal.json) | [lines](piloto2/results/B1/lines.json) | [fontes](piloto2/runs/B1/) |
| [C1](piloto2/results/C1/) | [CLI](piloto2/logs/C1.jsonl) | [err](piloto2/logs/C1.err) | [err](piloto2/logs/C1-judge.err) | [score](piloto2/results/C1/score.json) | [metrics](piloto2/results/C1/metrics.json) | [timing](piloto2/results/C1/timing.json) | [delegations](piloto2/results/C1/delegations.json) | [principal](piloto2/results/C1/principal.json) | [lines](piloto2/results/C1/lines.json) | [fontes](piloto2/runs/C1/) |

### Benchmark inicial de chat

- A1 · [nota](../../bench/results/A1/score.json) · [uso e tempo](../../bench/results/A1/meta.json) · [auditoria](../../bench/results/A1/audit.json) · [projeto](../../bench/runs/A1/)
- B1 · [nota](../../bench/results/B1/score.json) · [uso e tempo](../../bench/results/B1/meta.json) · [auditoria](../../bench/results/B1/audit.json) · [projeto](../../bench/runs/B1/)
- B2 · [nota](../../bench/results/B2/score.json) · [uso e tempo](../../bench/results/B2/meta.json) · [auditoria](../../bench/results/B2/audit.json) · [projeto](../../bench/runs/B2/)
- A2 · [nota](../../bench/results/A2/score.json) · [uso e tempo](../../bench/results/A2/meta.json) · [auditoria](../../bench/results/A2/audit.json) · [projeto](../../bench/runs/A2/)
- A3 · [nota](../../bench/results/A3/score.json) · [uso e tempo](../../bench/results/A3/meta.json) · [auditoria](../../bench/results/A3/audit.json) · [projeto](../../bench/runs/A3/)
- B3 · [nota](../../bench/results/B3/score.json) · [uso e tempo](../../bench/results/B3/meta.json) · [auditoria](../../bench/results/B3/audit.json) · [projeto](../../bench/runs/B3/)

O chat não tem JSONL público. Os campos recuperáveis vêm de meta.json, score.json e audit.json. [Histórico e validação](../../bench/results/RELATORIO.md) · [Controles](../../bench/validation/) · [Avaliador](../../bench/judge/)

## Acesso por tipo de evidência

Os [controles posteriores à crítica](completo/controles.json) trazem build (saída e diagnóstico de compilação) e C3 (operação, entrada, pixels e Ir por quadro e lote). Os [eventos desses controles](completo/events-controles.txt) integram o CSV de eventos. Estes diagnósticos estão fora das notas e dos cenários de operacoes.csv. O [código](../revisao/controles.py) usa cópias temporárias.

| Arquivo ou grupo | Formato e conteúdo | Onde procurar |
|---|---|---|
| logs/*.jsonl | Um evento do CLI por linha, em ordem. type, subtype, written_at, message, task_id, tool_use_id, usage e result conforme o evento. Custos acumulados apenas no último result | [Principal](principal/logs/) · [Gestão](piloto1/logs/) · [Nim antigo](piloto2/logs/) · [Interrupção](interrupcoes/C2/logs/) |
| score.json | Nota, resultados por lote, políticas, erro de compilação e perfis quando executados. Em gestão, tests, checks e choices | [Principal](principal/results/) · [Gestão](piloto1/results/) · [Nim antigo](piloto2/results/) |
| Callgrind e Massif | profiles contém op, pixels, Ir, Ir_per_pixel, peak_bytes e points. O pico geral e memory_points ficam na raiz. Os arquivos temporários dos instrumentos não foram arquivados | [Exemplo](principal/results/A1/score.json) · [Tabela](tabelas/operacoes.csv) |
| metrics.json e timing.json | Último total_cost_usd, modelUsage com custos e tokens, modelos, ferramentas, num_turns, is_error. start, finish, elapsed_s e listas de totais e durações | [Exemplo de uso](principal/results/B1/metrics.json) · [Exemplo com resultados repetidos](principal/results/B1/timing.json) |
| delegations.json, principal.json e lines.json | Lista de pedidos com id, descrição e prompt. Lista de comandos e edições do principal. Objeto de caminhos e linhas físicas | [Exemplo B3](principal/results/B3/) · [Projetos](principal/runs/) |
| revisao.md, exit, *.err | Auditoria em texto, código inteiro do processo, avisos e stderr. Arquivo vazio indica ausência de saída naquele canal | [B1](principal/results/B1/revisao.md) · [B2](principal/results/B2/revisao.md) · [B3](principal/results/B3/revisao.md) |
| Ordem e eventos Docker | Texto com hora local de lançamento ou eventos Unix por contêiner | [Lançamentos 1](principal/logs/bloco.log) · [2](principal/logs/bloco2.log) · [3](principal/logs/bloco3.log) · [Eventos 1](principal/results/events-1.txt) · [2](principal/results/events-2.txt) · [3](principal/results/events-3.txt) · [B1](principal/results/B1/docker-events.txt) · [C2 parcial](interrupcoes/C2/results/events-2a.txt) |
| Reavaliações | Mesmo formato de score, sem nova chamada ao modelo. recheck.json no piloto Nim confirma a regra antiga. replay usa a nova | [A1](principal/results/replay-A1.json) · [B1](principal/results/replay-B1.json) · [C1](principal/results/replay-C1.json) · [B1 com mais memória](sensibilidade/results/B1/sensitivity.json) · [B3](sensibilidade/results/B3/sensitivity.json) · [Eventos](sensibilidade/results/events-sens.txt) · [Saída](sensibilidade/logs/sens.log) |
| Validação | JSON de referências, JSONL de mutantes, diagnósticos em logs | [Escalar 1](principal/results/final-ref1.json) · [2](principal/results/final-ref2.json) · [3](principal/results/final-ref3.json) · [Vetorizada](principal/results/vector.json) · [Mutantes](principal/results/mutants.jsonl) · [Juiz de gestão](piloto1/judge/) · [Juiz Nim antigo](piloto2/judge/) · [Juiz congelado](../judge/) |
| Pré-testes e versões | Texto com modelos e último JSON de uso. participant.id e judge.id guardam os hashes Docker. Versões do CLI nos eventos init | [Gestão](piloto1/results/preflight.txt) · [Nim antigo](piloto2/results/preflight.txt) · [Principal](principal/results/preflight.txt) · [Imagem do participante](principal/results/participant.id) · [Imagem do juiz](principal/results/judge.id) · [Versões](../judge/VALIDACAO.md) |
| Integridade | TSV com caminho na série, SHA-256 original e público e bytes. freeze.sha256 registra arquivos do protocolo | [Gestão](piloto1/hashes-piloto1.tsv) · [Nim antigo](piloto2/hashes-piloto2.tsv) · [Bloco 1](principal/hashes-1.tsv) · [2](principal/hashes-2.tsv) · [3](principal/hashes-3.tsv) · [C2](interrupcoes/C2/hashes.tsv) · [Sensibilidade](sensibilidade/hashes.tsv) · [Manifesto original](principal/results/freeze.sha256) |
| Extratos derivados | Representações para leitura e auditoria. Não são rodadas adicionais | [Fontes do relatório](completo/) · [Análise principal](../analise/) |

## Revisão editorial posterior

As revisões não são sessões de programação. Consulte o [primeiro JSON](../revisao/claude-critica.json), o [segundo JSON](../revisao/claude-critica-2.json), os [prompts e pareceres](../revisao/) e a [contabilidade separada](completo/revisoes.json). Os JSON originais guardam o texto result, total_cost_usd, modelUsage e duration_ms. A saída Markdown é o conteúdo literal de result.

## Dicionário dos CSVs

### sessoes.csv

| Colunas | Definição |
|---|---|
| serie, sessao, tentativa | benchmark1, piloto1, piloto2 ou principal. Letra da variante e bloco. Número da tentativa a partir de 1. A C2 principal válida é a tentativa 2 |
| incluida, entrega, nota | 1 se pertence à análise principal. pontuada no chat, valida para sucesso, compilacao_137 para os OOM do juiz, pixels para incorreção, cota para a tentativa parcial. Nota da regra original da série, inclusive o zero da pasta parcial, excluído da análise |
| usd, inicio, fim, segundos, ultimo_ms | Custo total estimado pelo CLI, horários ISO do primeiro e último evento útil, duração observada em segundos e duration_ms do último result. No chat valem custo e segundos registrados em meta.json |
| turnos, turnos_ultimo, delegacoes | Soma de num_turns dos segmentos result, valor apenas do último segmento e quantidade de chamadas. No chat contam-se as entradas delegates de audit.json |
| opus_*, sonnet_*, haiku_* | Respectivamente claude-opus-5-6, claude-sonnet-5-6 e claude-haiku-5-5. Sufixos usd, entrada, saida, cache_criado, cache_lido, raciocinio correspondem a costUSD, inputTokens, outputTokens, cacheCreationInputTokens, cacheReadInputTokens e thinkingTokens. Não some raciocínio de novo à saída. Modelo ausente fica vazio |
| readme, precedencia, serial2_http, doc_ajuste | Presença de README.md na raiz (1 ou 0). Em gestão, erro simultâneo, status HTTP do segundo serial e classificação do ajuste publicada no PILOTO.md |
| linhas_app, linhas_testes, linhas_build | Linhas físicas de aplicação, testes incluindo medições, e build.sh separado em Nim. Em gestão, contagens Python de metrics. No chat, apenas Python de app e tests, sem interface estática |
| fonte | Pasta de resultados relativa a este índice |
| Ir_1 a Ir_5, pico_bytes, pontos_memoria | Instruções totais por operação, maior pico em bytes, pontos de memória. Ausentes sem perfil |
| empate, borda, doc_nim | Política única inferida pelo juiz, up para cima e replicate para replicação. doc_nim busca no README os trechos “cima” e “replic” para identificar a explicação explícita nesta amostra. A leitura humana está nas auditorias. Sem README marca ausente |

### delegacoes.csv

| Colunas | Definição |
|---|---|
| serie, sessao, tentativa | Mesma chave de sessoes.csv |
| id, agente, modelo, escopo, assincrona | ID de uso da ferramenta, tipo de agente, modelo observado nas mensagens com parent_tool_use_id correspondente e descrição do pedido. assincrona é 1 para is_backgrounded verdadeiro no evento task_started, 0 para falso. No chat, modelo pela configuração do agente e eventual override, sem prompt individual disponível |
| usd, tokens, duracao_ms | Custo individual quando registrado, total_tokens e duration_ms de usage na notificação. Os eventos disponíveis não discriminam dólares por chamada. O campo usd fica vazio, sem ratear o custo do modelo |
| intervalo_s, status, interrompida, linha_log | Segundos entre task_started e task_notification para o mesmo ID, estado terminal, 1 para stopped e 0 para completed, número da linha da notificação no JSONL a partir de 1. Não some tempos concorrentes. No chat só consta a referência de linha histórica de delegates |

### operacoes.csv

| Colunas | Definição |
|---|---|
| serie, sessao, tentativa, cenario | Chave da sessão Nim mais original, reescala dos projetos antigos ou compilacao_2500 para sensibilidade. Os controles de calibração não são participantes |
| op, pixels, Ir, Ir_por_pixel | 1 reconstrução, 2 média, 3 Sobel, 4 contraste, 5 distância. Pixels de saída do lote, instruções totais e quociente |
| pico_bytes, pontos, fonte | Pico do lote pelo Massif, componente de instruções da nota e arquivo de origem relativo a este índice. Sem perfil, mantém-se uma linha por operação com medições vazias |

### eventos_docker.csv

| Colunas | Definição |
|---|---|
| fonte, linha, unix, utc | Caminho do registro relativo a este índice, linha a partir de 1 e hora em segundos Unix e ISO UTC |
| acao, container, imagem, saida | Evento Docker, ID completo, nome da imagem e código de saída se disponível |
| repetida | 1 se a linha literal já apareceu em outra posição, inclusive cópias sobrepostas de B1 e C2. Mantemos todas. A resolução de segundos não permite afirmar que eventos iguais são duplicatas reais. O contêiner deve ser associado pelo intervalo e ID, não apenas pela imagem |

## Reprodução

Execute `python3 bench2/dados/tabelas/gerar.py` na raiz. O [gerador](tabelas/gerar.py) lê os brutos, recompõe os quatro CSVs e o inventário, sem editar as fontes. O arquivo de eventos cobre apenas os registros disponíveis. Nenhuma medição ausente é preenchida com uma estimativa.
