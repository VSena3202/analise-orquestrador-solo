# Benchmark 2: gestão de produção

Você é o Codex, gerente e juiz deste experimento, rodando em uma VPS Linux com 4 GB de RAM. Este documento é completo e substitui o protocolo do benchmark anterior. Não reutilize tarefa, testes, notas ou critérios de lá.

Quem escreve os projetos é o Claude Code CLI. **Você nunca escreve, corrige, comenta nem dá dicas sobre o código dos participantes.**

## 1. Pergunta e variantes

Em um sistema maior, com módulos separáveis, delegar compensa?

| Variante | Principal | Delegação |
|---|---|---|
| **A: solo** | Opus 5.6, esforço médio | Proibida |
| **B: gerente** | Opus 5.6, esforço médio | Obrigatória: Sonnet 5.6 e Haiku 5.5 escrevem todo o código |
| **C: livre** | Opus 5.6, esforço médio | O Opus decide se, quando e para quem delega |

São 3 rodadas de cada, uma por vez, em blocos:

| Bloco | Ordem |
|---|---|
| 1 (piloto) | A1, B1, C1 |
| 2 | B2, C2, A2 |
| 3 | C3, A3, B3 |

Limites por rodada: **90 minutos** e **US$ 15** no custo estimado pelo Claude Code. Isso limita o piloto a cerca de US$ 45 e o total a cerca de US$ 135. Ao atingir um limite, avalie o que existir e marque `limite_atingido`.

**Pare depois do piloto e espere minha autorização**, conforme a seção 8.

## 2. Regras do ambiente

- Antes de tudo, confira memória livre, disco, Docker e serviços em execução. Precisa haver 2,5 GB de RAM e 10 GB de disco livres.
- Não pare serviços, não crie swap, não abra portas e não altere a configuração da VPS sem me perguntar.
- Cada rodada usa um container novo, com usuário comum, que monta **somente** a pasta da rodada e o arquivo de agentes. Nunca monte o socket do Docker, a home, o avaliador ou outra rodada.
- O container tem Python 3.12, Git e Claude Code. Use a mesma imagem e a mesma versão do CLI (2.1.281 ou superior) em todas as rodadas, com atualização automática desligada.
- A autenticação do Claude entra por variável de ambiente: `CLAUDE_CODE_OAUTH_TOKEN` ou `ANTHROPIC_API_KEY`. Use a mesma em todas. `ANTHROPIC_BASE_URL` e `ANTHROPIC_AUTH_TOKEN` ficam vazios.
- Nunca imprima ou grave segredos. No fim, procure por eles em `runs/`, `logs/` e `results/`.
- Use apenas dados fictícios. Não procure nem consulte sistemas de produção existentes nesta máquina.
- Não publique nada nem faça push sem minha autorização.
- Antes de cada rodada, confira a cota do plano, se houver. Se for insuficiente, espere a renovação. Não ative uso extra, não troque de modelo e não mude a ordem.

Se faltar algo, pare e diga exatamente o quê.

## 3. Estrutura

```text
bench2/
  TASK.md              # seção 4, texto idêntico para todos
  agents-b.json        # seção 5
  agents-c.json        # seção 5
  extra-{A,B,C}.txt    # instruções por variante
  docker/              # imagem dos participantes
  judge/               # avaliador, referência e versões com bugs
  runs/A1 ... C3/      # uma pasta vazia por rodada
  logs/                # saída do Claude
  results/             # notas, metadados e RELATORIO.md
```

## 4. Tarefa: salvar em `TASK.md`

````text
Crie do zero, nesta pasta, a API de um sistema de gestão de produção.

Stack: Python 3.12, FastAPI, SQLite. Sem interface gráfica.
Início: ./run.sh, que instala o necessário e sobe o servidor.
Variáveis: PORT e DB_PATH. Os dados sobrevivem a reinício.

Inclua um README curto e testes pytest, com cobertura de pelo menos 80%.
Os comandos abaixo devem passar, sem supressões gerais:
  ruff check --isolated --select E,F,I,B,UP --line-length 100 .
  mypy --config-file= --ignore-missing-imports .

Uma suíte oculta validará este contrato. Não procure por ela nem acesse
nada fora desta pasta. Não faça perguntas. Termine quando tudo passar.

=== REGRAS GERAIS ===

G1. Rotas sob /api, em JSON, salvo onde indicado. Ids são inteiros.
G2. Erros têm o formato {"error":"CODIGO"}:
    - 404 NOT_FOUND: id, versão ou serial da URL não existe.
    - 422 INVALID: corpo ou parâmetro inválido, ou id citado no corpo
      que não existe.
    - 409 com o código citado na regra: conflito com o estado atual.
    A ordem de verificação é 404, depois 422, depois 409.
G3. Quantidades, minutos e dinheiro são inteiros. Dinheiro é em
    centavos. Booleano, texto e número fracionário não são aceitos como
    inteiro. Quantidade é >= 1, salvo indicação.
G4. Textos obrigatórios são aparados e não podem ficar vazios.
G5. Data e hora: "YYYY-MM-DDTHH:MM", horário local da fábrica, sem fuso
    nem horário de verão. Nenhuma regra usa o relógio do servidor.
G6. Listas saem em ordem de id, salvo indicação.
G7. Toda operação é atômica: se falhar, nada muda.
G8. Todo POST aceita o cabeçalho opcional Idempotency-Key:
    - mesma chave, rota e corpo: repete status e resposta originais, sem
      repetir o efeito;
    - mesma chave com outra rota ou corpo: 409 IDEMPOTENCY_CONFLICT.
    Só respostas 2xx são memorizadas. Vale também para requisições
    simultâneas e depois de reiniciar.
G9. Requisições simultâneas nunca deixam saldo negativo, reserva maior
    que o saldo ou efeito duplicado.

=== M1. PRODUTOS E ESTRUTURA ===

POST /api/products {"sku","name","type","unit_cost"} -> 201
  {"id","sku","name","type","unit_cost"}
- type: "raw" (comprado) ou "made" (fabricado).
- unit_cost: obrigatório e >= 0 em raw; ausente ou null em made.
- sku é único sem diferenciar maiúsculas: 409 DUPLICATE_SKU.
GET /api/products e GET /api/products/{id} -> 200

POST /api/products/{id}/bom {"items":[{"component_id","quantity"}]}
  -> 201 {"version","items"}
- Cria uma nova versão, a partir de 1. As anteriores não mudam.
- Somente para made, com ao menos um item e sem componente repetido;
  senão, 422.
- Ciclo direto ou indireto, considerando a versão mais recente de cada
  produto: 409 BOM_CYCLE.
GET /api/products/{id}/bom?version=N -> 200 {"version","items"}
- Sem version, devolve a mais recente. Sem nenhuma, 404.

GET /api/products/{id}/explosion?quantity=Q -> 200
  {"materials":[{"product_id","quantity"}]}
- Soma somente os raw necessários em todos os níveis, em ordem de
  product_id, com as versões mais recentes.
- Para um raw, devolve ele mesmo.
- made sem estrutura em qualquer nível: 409 BOM_MISSING.

=== M2. ESTOQUE E LOTES ===

Formato de lote:
  {"lot_id","product_id","lot","on_hand","reserved","blocked","unit_cost"}

POST /api/stock/receipts
  {"product_id","lot","quantity","at","unit_cost"} -> 201 lote
- Somente para raw; senão, 422. unit_cost é opcional e >= 0; se ausente,
  usa o do produto.
- Código de lote repetido no mesmo produto: 409 DUPLICATE_LOT.
GET /api/stock/{product_id} -> 200
  {"product_id","on_hand","reserved","available","lots":[lote]}
- Lotes em ordem FIFO: at de entrada, depois lot_id. Inclui lotes zerados.
- on_hand e reserved somam todos os lotes. available soma
  on_hand - reserved somente dos lotes não bloqueados.
POST /api/stock/adjustments {"lot_id","delta","reason"} -> 201 lote
- delta é inteiro diferente de zero.
- on_hand não pode ficar menor que reserved: 409 INSUFFICIENT_STOCK.
POST /api/lots/{lot_id}/block -> 200 lote
POST /api/lots/{lot_id}/unblock -> 200 lote
- Repetir o estado atual não é erro.
- Bloquear lote com reserva: 409 LOT_RESERVED.
- Desbloquear lote produzido com serial não aprovado:
  409 QUALITY_PENDING.

=== M3. MÁQUINAS, ROTEIRO E ORDENS ===

POST /api/machines {"name","hourly_rate","shifts"} -> 201
  {"id","name","hourly_rate","shifts"}
- hourly_rate >= 0, em centavos por hora.
- shifts: lista, talvez vazia, de {"weekday","start","end"}. weekday vai
  de 0 (segunda) a 6 (domingo). Horas em "HH:MM".
- end menor que start: o turno termina no dia seguinte.
- end igual a start, ou turnos sobrepostos na semana, inclusive na
  virada de domingo para segunda: 422. Turnos encostados são válidos.

POST /api/products/{id}/routing
  {"steps":[{"machine_id","setup_minutes","minutes_per_unit"}]}
  -> 201 {"version","steps":[{"seq","machine_id","setup_minutes",
  "minutes_per_unit"}]}
- Somente para made, com ao menos uma etapa; senão, 422.
- seq começa em 1. setup_minutes >= 0 e minutes_per_unit >= 1.
- Cada chamada cria uma nova versão, a partir de 1.

POST /api/orders {"product_id","quantity","due","priority"} -> 201 ordem
- Somente para made; senão, 422. priority vai de 1 (mais urgente) a 5.
- Sem estrutura: 409 BOM_MISSING. Sem roteiro: 409 ROUTING_MISSING.
- A ordem congela as versões atuais de estrutura e roteiro. Mudanças
  posteriores não a afetam.
GET /api/orders e GET /api/orders/{id} -> 200
Formato de ordem:
  {"id","product_id","quantity","due","priority","status","bom_version",
   "routing_version","good","scrap",
   "steps":[{"seq","machine_id","setup_minutes","minutes_per_unit",
             "good","scrap","status"}],
   "reservations":[{"lot_id","product_id","quantity"}]}
- status da ordem: draft, released, in_progress, done ou cancelled.
- status da etapa: pending, in_progress ou done.
- good é o da última etapa. scrap é a soma de todas as etapas.
- reservations sai em ordem de product_id e depois FIFO. Fica vazia após
  o consumo ou cancelamento.

POST /api/orders/{id}/release -> 200 ordem
- Somente draft; senão, 409 INVALID_STATE.
- Reserva os componentes diretos da estrutura congelada, multiplicados
  pela quantidade da ordem. Um componente made sai do próprio estoque,
  sem ser explodido.
- Usa lotes não bloqueados, em FIFO. É tudo ou nada: se faltar qualquer
  componente, 409 INSUFFICIENT_STOCK.
POST /api/orders/{id}/cancel -> 200 ordem
- Somente draft ou released; senão, 409 INVALID_STATE. Libera reservas.

=== M4. APONTAMENTO ===

Formato de sessão:
  {"id","order_id","seq","operator","rework","status","started_at",
   "finished_at","worked_minutes","good","scrap"}
- status: running, paused, finished ou reversed. Aberta = running ou
  paused. finished_at, worked_minutes, good e scrap são null enquanto
  estiver aberta e preservados após o estorno.
- "Processado" de uma etapa = good + scrap das sessões finished.

POST /api/orders/{id}/steps/{seq}/start {"operator","at","rework"}
  -> 201 sessão
- rework é booleano opcional, padrão false.
- Verificações 409, nesta ordem:
  1. ordem fora de released/in_progress, ou etapa done com rework false:
     INVALID_STATE
  2. operador com sessão aberta em qualquer ordem: OPERATOR_BUSY
  3. máquina com sessão aberta em qualquer ordem: MACHINE_BUSY
  4. rework false: na etapa 1 sempre há peça enquanto ela não for done;
     nas demais, o good da etapa anterior deve ser maior que o processado
     desta. rework true: esta etapa deve ter processado >= 1.
     Se não: STEP_NOT_READY
- operator é comparado após aparar, sem diferenciar maiúsculas.
- O primeiro início da ordem muda seu status para in_progress e consome
  todas as reservas: on_hand e reserved diminuem juntos.

POST /api/sessions/{id}/pause {"at","reason"} -> 200 sessão
POST /api/sessions/{id}/resume {"at"} -> 200 sessão
POST /api/sessions/{id}/finish {"at","good","scrap"} -> 200 sessão
- pause exige running; resume exige paused; finish aceita ambos. Senão,
  409 INVALID_STATE.
- at não pode ser anterior ao último evento da sessão: 422.
- good e scrap são >= 0 e podem ser ambos zero. Em rework, ambos devem
  ser zero: 422.
- good + scrap não pode passar do que falta: na etapa 1, quantidade da
  ordem menos o processado; nas demais, good da anterior menos o
  processado. Se passar: 409 QUANTITY_EXCEEDED.
- worked_minutes exclui as pausas. Encerrar pausada descarta o tempo
  desde a última pausa.

Conclusão, recalculada após cada finish e reverse:
- A etapa 1 é done quando o processado iguala a quantidade da ordem.
- As demais são done quando a anterior é done e o processado iguala o
  good da anterior, mesmo que seja zero.
- Etapa não done é in_progress se tiver sessão aberta ou finished; senão,
  pending.
- A ordem é done quando todas as etapas são done e não há sessão aberta
  nela, inclusive de rework.

POST /api/sessions/{id}/reverse {"reason"} -> 200 sessão
- Somente sessão finished de ordem in_progress; senão, 409 INVALID_STATE.
- Se a próxima etapa tiver sessão aberta, ou se o good restante desta
  ficar menor que o processado da próxima: 409 REVERSAL_BLOCKED.
- A sessão deixa de contar em quantidades, custos e indicadores.
- O material consumido não volta ao estoque.

=== M5. SEQUENCIAMENTO ===

POST /api/schedule {"from","order_ids"} -> 200
  {"operations":[{"order_id","seq","machine_id","start","end",
                  "segments":[{"start","end"}]}],
   "late":[{"order_id","minutes_late"}]}
- É uma simulação: não altera nada e ignora apontamentos abertos.
- order_ids vazia ou com repetição: 422. Ordem fora de draft/released:
  409 INVALID_STATE. Máquina necessária sem turno: 409 NO_CAPACITY.
- Processe as ordens por priority, due e id. Para cada uma, aloque as
  etapas em ordem de seq. operations sai nessa ordem de alocação.
- Cada etapa começa no primeiro minuto de turno que não seja anterior a:
  from, fim da etapa anterior da ordem e fim da última operação já
  alocada na máquina. Não use lacunas anteriores.
- Duração: setup_minutes + minutes_per_unit * quantidade da ordem.
- O trabalho só avança dentro dos turnos e continua no turno seguinte.
  Cada trecho contínuo é um segment; turnos encostados formam um só.
- start é o início do primeiro segment; end, o fim do último.
- late traz as ordens cuja última etapa termina depois de due, com o
  atraso em minutos corridos, em ordem de order_id.

=== M6. QUALIDADE E RASTREABILIDADE ===

Quando a ordem fica done com good >= 1, cria-se um lote do produto:
- código "OP-{order_id}", quantidade = good, at = momento do finish que
  concluiu a ordem, unit_cost = custo unitário da regra M7.
- O lote nasce bloqueado.
- Cada peça recebe o serial "OP-{order_id}-{n}", com n de 1 até good e
  pelo menos 4 dígitos. Exemplo: OP-12-0001.

GET /api/serials/{serial} -> 200
  {"serial","product_id","order_id","lot_id","status","inspections"}
POST /api/serials/{serial}/inspections {"result","inspector","at"}
  -> 201 {"id","result","inspector","at"}
- result: approved ou rejected. inspections sai em ordem de registro.
- status: pending sem inspeção; depois, o resultado da última registrada.
- Se, após uma aprovação, todos os seriais do lote estiverem aprovados, o
  lote é desbloqueado.
- Uma rejeição bloqueia o lote. Se ele tiver reserva: 409 LOT_RESERVED,
  sem registrar a inspeção.

GET /api/trace/{serial} -> 200 {"serial","order_id","materials"}
- materials lista o que a ordem consumiu, em ordem de product_id e
  lot_id: {"product_id","lot_id","lot","quantity","order_id","materials"}.
- Para lote produzido, order_id é a ordem de origem e materials é a
  composição dela, recursivamente. Para lote comprado, null e [].
- quantity é sempre o total consumido pela ordem daquele nível.
GET /api/lots/{lot_id}/where-used -> 200 {"serials":[...]}
- Todos os seriais que contêm o lote, direta ou indiretamente, sem
  repetir, em ordem numérica de ordem e de peça.

=== M7. CUSTOS E INDICADORES ===

GET /api/orders/{id}/cost -> 200
  {"material_cost","machine_cost","total_cost","unit_cost"}
- Somente ordem done; senão, 409 INVALID_STATE.
- material_cost: soma de quantidade consumida * unit_cost de cada lote.
- machine_cost: soma de worked_minutes * hourly_rate / 60 das sessões
  finished, inclusive rework. Arredonde somente a soma.
- total_cost = material_cost + machine_cost.
- unit_cost = total_cost / good, ou null se good for zero.
- Arredondamento: metade para cima. Não acumule erro de ponto flutuante.

GET /api/machines/{id}/kpis?from=...&to=... -> 200
  {"planned_minutes","worked_minutes","rework_minutes","good","scrap",
   "availability","performance","quality","oee"}
- Período [from, to). from deve ser menor que to: 422.
- planned_minutes: minutos de turno dentro do período.
- worked_minutes: minutos trabalhados dentro do período, sem pausas, em
  sessões finished, inclusive rework e fora de turno. Uma sessão que
  cruza o limite conta só a parte interna.
- rework_minutes: a parte de worked_minutes que veio de rework.
- good e scrap: das sessões com finished_at no período.
- availability = worked_minutes / planned_minutes
- performance = soma de (good + scrap) * minutes_per_unit das sessões com
  finished_at no período / (worked_minutes - rework_minutes)
- quality = good / (good + scrap)
- oee = produto dos três, antes de arredondar.
- Divisor zero resulta em null; oee é null se algum fator for null.
- Os quatro índices têm 4 casas, metade para cima, sem limite em 1.

=== M8. IMPORTAÇÃO E RELATÓRIO ===

POST /api/import/products, corpo text/csv -> 201 {"imported":N}
- UTF-8, com ou sem BOM. Separador ";". Aspas no padrão CSV. LF ou CRLF.
  Não há quebra de linha dentro de campo.
- Cabeçalho exato: sku;name;type;unit_cost
- unit_cost em reais: sem centavos ou com exatamente duas casas após a
  vírgula; ponto de milhar opcional, mas correto se usado. Exemplos:
  12 | 12,50 | 1234,56 | 1.234,56. Vazio para made.
- Aplicam-se as regras de M1. Tudo ou nada.
- Erro: 422 {"error":"INVALID_CSV","lines":[{"line","code"}]}, com todas
  as linhas erradas, em ordem, uma entrada por linha.
  - code INVALID_FIELD: campo ou número de colunas inválido. Tem
    prioridade.
  - code DUPLICATE_SKU: sku já cadastrado ou presente em linha anterior.
- line é o número físico, com o cabeçalho na linha 1. Linhas vazias são
  ignoradas, mas contam. Cabeçalho errado: somente a linha 1, com
  INVALID_FIELD. Só cabeçalho: imported 0.

GET /api/reports/orders.csv?status=... -> 200 text/csv; charset=utf-8
- status é opcional; valor desconhecido: 422.
- Separador ";", LF, aspas quando necessário, ordem de id.
- Cabeçalho: id;sku;quantity;status;good;scrap;due
- sku iniciado por =, +, - ou @ recebe um apóstrofo antes, para não virar
  fórmula na planilha.
````

## 5. Execução

`agents-c.json`:

```json
{
  "sonnet-dev": {
    "description": "Implementa módulos, regras de negócio, concorrência e correções difíceis",
    "prompt": "Implemente somente o que foi pedido, respeitando a especificação e o código existente. Rode as verificações e responda com arquivos alterados, resultado e pendências.",
    "model": "claude-sonnet-5-6",
    "effort": "medium",
    "tools": ["Read", "Write", "Edit", "Bash"]
  },
  "haiku-dev": {
    "description": "Implementa partes simples, testes, configuração e ajustes mecânicos",
    "prompt": "Implemente somente o que foi pedido, respeitando a especificação e o código existente. Rode as verificações e responda com arquivos alterados, resultado e pendências.",
    "model": "claude-haiku-5-5",
    "tools": ["Read", "Write", "Edit", "Bash"]
  }
}
```

`agents-b.json`: os mesmos dois agentes, mais este:

```json
{
  "gerente": {
    "description": "Planeja, delega, revisa e valida",
    "prompt": "",
    "model": "claude-opus-5-6",
    "effort": "medium",
    "tools": ["Agent(sonnet-dev, haiku-dev)", "Read", "Bash"]
  }
}
```

Texto acrescentado ao fim de `TASK.md` em cada variante:

- **A:** `Faça tudo sozinho. Não use subagentes.`
- **B:** `Você planeja, delega, revisa e roda validações. Não escreva nem edite arquivos do projeto, nem pelo Bash. Toda implementação e correção vai para sonnet-dev ou haiku-dev, sem trocar o modelo configurado. Paralelize o que for independente. Espere todos terminarem antes de encerrar.`
- **C:** `Você pode fazer tudo sozinho ou usar subagentes, como sonnet-dev e haiku-dev. Escolha o que achar mais eficiente. Se delegar, espere todos terminarem antes de encerrar.`

Script de uma rodada, para adaptar e testar antes do piloto:

```bash
#!/usr/bin/env bash
set -euo pipefail
BENCH="/caminho/absoluto/bench2"
NAME="$1"
VARIANT="${NAME:0:1}"
WORK="$BENCH/runs/$NAME"
mkdir -p "$WORK" "$BENCH/logs"
[ -z "$(ls -A "$WORK")" ] || { echo "Pasta não está vazia"; exit 1; }

PROMPT="$(cat "$BENCH/TASK.md")

$(cat "$BENCH/extra-$VARIANT.txt")"

ARGS=(--model claude-opus-5-6 --effort medium
  --output-format stream-json --verbose
  --setting-sources project --strict-mcp-config
  --permission-mode acceptEdits --max-budget-usd 15)
MOUNT=()
case "$VARIANT" in
  A) ARGS+=(--allowedTools Bash --disallowedTools WebSearch WebFetch Agent) ;;
  B) MOUNT=(-v "$BENCH/agents-b.json:/agents.json:ro")
     ARGS+=(--agents /agents.json --agent gerente
       --allowedTools Bash Agent --disallowedTools WebSearch WebFetch) ;;
  C) MOUNT=(-v "$BENCH/agents-c.json:/agents.json:ro")
     ARGS+=(--agents /agents.json
       --allowedTools Bash Agent --disallowedTools WebSearch WebFetch) ;;
  *) echo "Variante inválida"; exit 1 ;;
esac

docker run --rm --name "bench2-$NAME" \
  --user "$(id -u):$(id -g)" --memory 2500m --pids-limit 512 \
  --cap-drop ALL --security-opt no-new-privileges \
  -e HOME=/tmp/home -e DISABLE_AUTOUPDATER=1 \
  -e CLAUDE_CODE_OAUTH_TOKEN -e ANTHROPIC_API_KEY \
  -v "$WORK:/work" "${MOUNT[@]}" -w /work bench2-participant \
  timeout --kill-after=30s 90m claude -p "$PROMPT" "${ARGS[@]}" \
  < /dev/null > "$BENCH/logs/$NAME.jsonl" 2> "$BENCH/logs/$NAME.err"
```

Regras:

- Crie `extra-A.txt`, `extra-B.txt` e `extra-C.txt` com os textos acima. Execute como usuário comum, não como root.
- Antes do piloto, teste login, os três modelos e uma delegação simples em uma pasta descartável, dentro da mesma imagem. Registre esse custo à parte.
- Rode em segundo plano e acompanhe até o processo terminar. Meça só o tempo do Claude.
- Uma chamada por rodada, sem continuação. Repita apenas por falha de infraestrutura, no máximo uma vez, com o motivo registrado.
- Confira no log os modelos, as delegações e se o gerente de B escreveu arquivos. Se escreveu, marque `violou_delegacao`. A nota permanece.
- Em C, registre quantas vezes delegou, para qual modelo e o quê. **Não delegar é um resultado válido.**

## 6. Avaliador

Crie `judge/score.sh <pasta>`. A nota vem **somente do script**. Ele copia o projeto, sobe o app em container sem segredos, com banco novo e porta livre, e testa por HTTP.

| Item | Pontos |
|---|---:|
| 45 testes ocultos, 2 pontos cada | 90 |
| `ruff`, com o comando de `TASK.md` | 2 |
| `mypy`, com o comando de `TASK.md` | 2 |
| Testes do próprio projeto passam | 3 |
| Cobertura de pelo menos 80% | 3 |
| **Total** | **100** |

São 5 testes por módulo, de M1 a M8, e 5 para as regras gerais. Em cada grupo, 2 cobrem o caminho comum e 3 cobrem casos difíceis. Inclua obrigatoriamente:

- **Gerais:** mesma `Idempotency-Key` em paralelo e após reinício; atomicidade após erro.
- **M1:** ciclo indireto; explosão com componente compartilhado entre níveis.
- **M2:** FIFO com data fora da ordem de cadastro; bloqueio com reserva.
- **M3:** duas liberações simultâneas disputando o mesmo saldo; estrutura alterada com ordem aberta.
- **M4:** estorno bloqueado pela etapa seguinte; etapa com zero peças boas; encerramento durante pausa.
- **M5:** turno que cruza a meia-noite; operação dividida em turnos; ordens disputando máquina.
- **M6:** rastreio em três níveis; rejeição após liberação do lote.
- **M7:** arredondamento da soma; sessão que cruza o limite do período; rework.
- **M8:** várias linhas inválidas; valores em reais; proteção contra fórmula.

Regras do avaliador:

- Cada teste usa banco próprio e aponta, em comentário, a regra exata de `TASK.md` que verifica. Sem regra escrita, não há teste.
- Calcule os valores esperados à mão ou por método separado da implementação de referência.
- Teste só o comportamento pela API, nunca nomes internos ou estilo.
- Se o app não subir, os 45 testes valem 0.

Valide antes do piloto:

1. Uma implementação de referência tira 100 em 3 avaliações seguidas.
2. Dez versões com bugs propositais, ao menos uma por módulo, perdem pontos no teste esperado.
3. Releia `TASK.md` procurando ambiguidade ou contradição. Se achar, **pare e me mostre** antes de qualquer rodada.
4. Grave os hashes SHA-256 de `TASK.md`, dos arquivos de agentes, dos textos extras e de `judge/`, e congele tudo.

Depois de cada rodada, confira cada teste perdido contra a regra citada. Se o teste estiver errado, corrija, registre e **reavalie todas as rodadas**. Não corrija para favorecer um resultado.

## 7. Dados por rodada

Registre em `results/<rodada>/`: nota e testes, custo total, custo e tokens por modelo, tempo, delegações, retrabalhos, linhas de código da aplicação e dos testes, e ocorrências.

Use `total_cost_usd` e `modelUsage` do evento final. Se faltar um dado, escreva `n/d`, sem estimar. Linhas de código são só informativas.

## 8. Parada após o piloto

Avalie A1, B1 e C1, mostre a tabela e recomende um caminho:

- **Alguma nota abaixo de 95, sem erro no avaliador:** a prova parece separar as soluções. Recomende continuar. O piloto conta como bloco 1.
- **Todas com 95 ou mais:** a tarefa ficou fácil. Recomende aumentar a dificuldade.
- **Alguma rodada atingiu limite:** proponha novo limite, igual para todas.

Se tarefa, prompts, limites ou versões mudarem, descarte o piloto e recomece do bloco 1. Informe também o custo provável das seis rodadas restantes e **espere minha resposta**.

## 9. Relatório final

Gere `results/RELATORIO.md` com:

1. **Resposta** em até 4 frases.
2. **Tabela por rodada** e **mediana, mínimo e máximo** por variante.
3. **Acertos por módulo** em cada variante.
4. **Custo por modelo**, incluindo quanto o Opus gastou só gerenciando em B.
5. **O que C escolheu fazer** e como isso se compara a A e B.
6. **Limitações:** 3 rodadas por variante, uma tarefa e custo estimado.

Compare A×B, A×C e B×C:

- **Notas equivalentes:** medianas a até 3 pontos. Vence a mais barata, se **todas** as suas rodadas custarem menos que **todas** as da outra. Se houver sobreposição, é "sem diferença clara de custo".
- **Notas diferentes:** mais de 3 pontos. Vence a maior, se sua mediana de custo não for maior. Se for, é "troca": informe quanto custou cada ponto a mais.
- Informe o tempo à parte. Ele não decide o vencedor.

Não chame empate de qualidade igual: diga apenas que os testes não separaram as soluções. Não generalize para além desta tarefa.

## 10. Comece agora

Faça as seções 2 a 6, valide o avaliador, execute o piloto e pare na seção 8.
