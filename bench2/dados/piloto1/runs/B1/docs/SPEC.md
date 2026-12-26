# Contrato da API

=== REGRAS GERAIS ===

G1. Rotas sob /api, em JSON, salvo onde indicado. Ids são inteiros.
G2. Erros têm o formato {"error":"CODIGO"}:
    - 404 NOT_FOUND: id, versão ou serial da URL não existe.
    - 422 INVALID: corpo ou parâmetro inválido, ou id citado no corpo que não existe.
    - 409 com o código citado na regra: conflito com o estado atual.
    A ordem de verificação é 404, depois 422, depois 409.
G3. Quantidades, minutos e dinheiro são inteiros. Dinheiro é em centavos. Booleano, texto e número fracionário não são aceitos como inteiro. Quantidade é >= 1, salvo indicação.
G4. Textos obrigatórios são aparados e não podem ficar vazios.
G5. Data e hora: "YYYY-MM-DDTHH:MM", horário local da fábrica, sem fuso nem horário de verão. Nenhuma regra usa o relógio do servidor.
G6. Listas saem em ordem de id, salvo indicação.
G7. Toda operação é atômica: se falhar, nada muda.
G8. Todo POST aceita o cabeçalho opcional Idempotency-Key:
    - mesma chave, rota e corpo: repete status e resposta originais, sem repetir o efeito;
    - mesma chave com outra rota ou corpo: 409 IDEMPOTENCY_CONFLICT.
    Só respostas 2xx são memorizadas. Vale também para requisições simultâneas e depois de reiniciar.
G9. Requisições simultâneas nunca deixam saldo negativo, reserva maior que o saldo ou efeito duplicado.

=== M1. PRODUTOS E ESTRUTURA ===

POST /api/products {"sku","name","type","unit_cost"} -> 201 {"id","sku","name","type","unit_cost"}
- type: "raw" (comprado) ou "made" (fabricado).
- unit_cost: obrigatório e >= 0 em raw; ausente ou null em made.
- sku é único sem diferenciar maiúsculas: 409 DUPLICATE_SKU.
GET /api/products e GET /api/products/{id} -> 200

POST /api/products/{id}/bom {"items":[{"component_id","quantity"}]} -> 201 {"version","items"}
- Cria uma nova versão, a partir de 1. As anteriores não mudam.
- Somente para made, com ao menos um item e sem componente repetido; senão, 422.
- Ciclo direto ou indireto, considerando a versão mais recente de cada produto: 409 BOM_CYCLE.
GET /api/products/{id}/bom?version=N -> 200 {"version","items"}
- Sem version, devolve a mais recente. Sem nenhuma, 404.

GET /api/products/{id}/explosion?quantity=Q -> 200 {"materials":[{"product_id","quantity"}]}
- Soma somente os raw necessários em todos os níveis, em ordem de product_id, com as versões mais recentes.
- Para um raw, devolve ele mesmo.
- made sem estrutura em qualquer nível: 409 BOM_MISSING.

=== M2. ESTOQUE E LOTES ===

Formato de lote: {"lot_id","product_id","lot","on_hand","reserved","blocked","unit_cost"}

POST /api/stock/receipts {"product_id","lot","quantity","at","unit_cost"} -> 201 lote
- Somente para raw; senão, 422. unit_cost é opcional e >= 0; se ausente, usa o do produto.
- Código de lote repetido no mesmo produto: 409 DUPLICATE_LOT.
GET /api/stock/{product_id} -> 200 {"product_id","on_hand","reserved","available","lots":[lote]}
- Lotes em ordem FIFO: at de entrada, depois lot_id. Inclui lotes zerados.
- on_hand e reserved somam todos os lotes. available soma on_hand - reserved somente dos lotes não bloqueados.
POST /api/stock/adjustments {"lot_id","delta","reason"} -> 201 lote
- delta é inteiro diferente de zero.
- on_hand não pode ficar menor que reserved: 409 INSUFFICIENT_STOCK.
POST /api/lots/{lot_id}/block -> 200 lote
POST /api/lots/{lot_id}/unblock -> 200 lote
- Repetir o estado atual não é erro.
- Bloquear lote com reserva: 409 LOT_RESERVED.
- Desbloquear lote produzido com serial não aprovado: 409 QUALITY_PENDING.

=== M3. MÁQUINAS, ROTEIRO E ORDENS ===

POST /api/machines {"name","hourly_rate","shifts"} -> 201 {"id","name","hourly_rate","shifts"}
- hourly_rate >= 0, em centavos por hora.
- shifts: lista, talvez vazia, de {"weekday","start","end"}. weekday vai de 0 (segunda) a 6 (domingo). Horas em "HH:MM".
- end menor que start: o turno termina no dia seguinte.
- end igual a start, ou turnos sobrepostos na semana, inclusive na virada de domingo para segunda: 422. Turnos encostados são válidos.

POST /api/products/{id}/routing {"steps":[{"machine_id","setup_minutes","minutes_per_unit"}]}
  -> 201 {"version","steps":[{"seq","machine_id","setup_minutes","minutes_per_unit"}]}
- Somente para made, com ao menos uma etapa; senão, 422.
- seq começa em 1. setup_minutes >= 0 e minutes_per_unit >= 1.
- Cada chamada cria uma nova versão, a partir de 1.

POST /api/orders {"product_id","quantity","due","priority"} -> 201 ordem
- Somente para made; senão, 422. priority vai de 1 (mais urgente) a 5.
- Sem estrutura: 409 BOM_MISSING. Sem roteiro: 409 ROUTING_MISSING.
- A ordem congela as versões atuais de estrutura e roteiro. Mudanças posteriores não a afetam.
GET /api/orders e GET /api/orders/{id} -> 200
Formato de ordem:
  {"id","product_id","quantity","due","priority","status","bom_version","routing_version","good","scrap",
   "steps":[{"seq","machine_id","setup_minutes","minutes_per_unit","good","scrap","status"}],
   "reservations":[{"lot_id","product_id","quantity"}]}
- status da ordem: draft, released, in_progress, done ou cancelled.
- status da etapa: pending, in_progress ou done.
- good é o da última etapa. scrap é a soma de todas as etapas.
- reservations sai em ordem de product_id e depois FIFO. Fica vazia após o consumo ou cancelamento.

POST /api/orders/{id}/release -> 200 ordem
- Somente draft; senão, 409 INVALID_STATE.
- Reserva os componentes diretos da estrutura congelada, multiplicados pela quantidade da ordem. Um componente made sai do próprio estoque, sem ser explodido.
- Usa lotes não bloqueados, em FIFO. É tudo ou nada: se faltar qualquer componente, 409 INSUFFICIENT_STOCK.
POST /api/orders/{id}/cancel -> 200 ordem
- Somente draft ou released; senão, 409 INVALID_STATE. Libera reservas.

=== M4. APONTAMENTO ===

Formato de sessão:
  {"id","order_id","seq","operator","rework","status","started_at","finished_at","worked_minutes","good","scrap"}
- status: running, paused, finished ou reversed. Aberta = running ou paused. finished_at, worked_minutes, good e scrap são null enquanto estiver aberta e preservados após o estorno.
- "Processado" de uma etapa = good + scrap das sessões finished.

POST /api/orders/{id}/steps/{seq}/start {"operator","at","rework"} -> 201 sessão
- rework é booleano opcional, padrão false.
- Verificações 409, nesta ordem:
  1. ordem fora de released/in_progress, ou etapa done com rework false: INVALID_STATE
  2. operador com sessão aberta em qualquer ordem: OPERATOR_BUSY
  3. máquina com sessão aberta em qualquer ordem: MACHINE_BUSY
  4. rework false: na etapa 1 sempre há peça enquanto ela não for done; nas demais, o good da etapa anterior deve ser maior que o processado desta. rework true: esta etapa deve ter processado >= 1. Se não: STEP_NOT_READY
- operator é comparado após aparar, sem diferenciar maiúsculas.
- O primeiro início da ordem muda seu status para in_progress e consome todas as reservas: on_hand e reserved diminuem juntos.

POST /api/sessions/{id}/pause {"at","reason"} -> 200 sessão
POST /api/sessions/{id}/resume {"at"} -> 200 sessão
POST /api/sessions/{id}/finish {"at","good","scrap"} -> 200 sessão
- pause exige running; resume exige paused; finish aceita ambos. Senão, 409 INVALID_STATE.
- at não pode ser anterior ao último evento da sessão: 422.
- good e scrap são >= 0 e podem ser ambos zero. Em rework, ambos devem ser zero: 422.
- good + scrap não pode passar do que falta: na etapa 1, quantidade da ordem menos o processado; nas demais, good da anterior menos o processado. Se passar: 409 QUANTITY_EXCEEDED.
- worked_minutes exclui as pausas. Encerrar pausada descarta o tempo desde a última pausa.

Conclusão, recalculada após cada finish e reverse:
- A etapa 1 é done quando o processado iguala a quantidade da ordem.
- As demais são done quando a anterior é done e o processado iguala o good da anterior, mesmo que seja zero.
- Etapa não done é in_progress se tiver sessão aberta ou finished; senão, pending.
- A ordem é done quando todas as etapas são done e não há sessão aberta nela, inclusive de rework.

POST /api/sessions/{id}/reverse {"reason"} -> 200 sessão
- Somente sessão finished de ordem in_progress; senão, 409 INVALID_STATE.
- Se a próxima etapa tiver sessão aberta, ou se o good restante desta ficar menor que o processado da próxima: 409 REVERSAL_BLOCKED.
- A sessão deixa de contar em quantidades, custos e indicadores.
- O material consumido não volta ao estoque.

=== M5. SEQUENCIAMENTO ===

POST /api/schedule {"from","order_ids"} -> 200
  {"operations":[{"order_id","seq","machine_id","start","end","segments":[{"start","end"}]}],
   "late":[{"order_id","minutes_late"}]}
- É uma simulação: não altera nada e ignora apontamentos abertos.
- order_ids vazia ou com repetição: 422. Ordem fora de draft/released: 409 INVALID_STATE. Máquina necessária sem turno: 409 NO_CAPACITY.
- Processe as ordens por priority, due e id. Para cada uma, aloque as etapas em ordem de seq. operations sai nessa ordem de alocação.
- Cada etapa começa no primeiro minuto de turno que não seja anterior a: from, fim da etapa anterior da ordem e fim da última operação já alocada na máquina. Não use lacunas anteriores.
- Duração: setup_minutes + minutes_per_unit * quantidade da ordem.
- O trabalho só avança dentro dos turnos e continua no turno seguinte. Cada trecho contínuo é um segment; turnos encostados formam um só.
- start é o início do primeiro segment; end, o fim do último.
- late traz as ordens cuja última etapa termina depois de due, com o atraso em minutos corridos, em ordem de order_id.

=== M6. QUALIDADE E RASTREABILIDADE ===

Quando a ordem fica done com good >= 1, cria-se um lote do produto:
- código "OP-{order_id}", quantidade = good, at = momento do finish que concluiu a ordem, unit_cost = custo unitário da regra M7.
- O lote nasce bloqueado.
- Cada peça recebe o serial "OP-{order_id}-{n}", com n de 1 até good e pelo menos 4 dígitos. Exemplo: OP-12-0001.

GET /api/serials/{serial} -> 200 {"serial","product_id","order_id","lot_id","status","inspections"}
POST /api/serials/{serial}/inspections {"result","inspector","at"} -> 201 {"id","result","inspector","at"}
- result: approved ou rejected. inspections sai em ordem de registro.
- status: pending sem inspeção; depois, o resultado da última registrada.
- Se, após uma aprovação, todos os seriais do lote estiverem aprovados, o lote é desbloqueado.
- Uma rejeição bloqueia o lote. Se ele tiver reserva: 409 LOT_RESERVED, sem registrar a inspeção.

GET /api/trace/{serial} -> 200 {"serial","order_id","materials"}
- materials lista o que a ordem consumiu, em ordem de product_id e lot_id: {"product_id","lot_id","lot","quantity","order_id","materials"}.
- Para lote produzido, order_id é a ordem de origem e materials é a composição dela, recursivamente. Para lote comprado, null e [].
- quantity é sempre o total consumido pela ordem daquele nível.
GET /api/lots/{lot_id}/where-used -> 200 {"serials":[...]}
- Todos os seriais que contêm o lote, direta ou indiretamente, sem repetir, em ordem numérica de ordem e de peça.

=== M7. CUSTOS E INDICADORES ===

GET /api/orders/{id}/cost -> 200 {"material_cost","machine_cost","total_cost","unit_cost"}
- Somente ordem done; senão, 409 INVALID_STATE.
- material_cost: soma de quantidade consumida * unit_cost de cada lote.
- machine_cost: soma de worked_minutes * hourly_rate / 60 das sessões finished, inclusive rework. Arredonde somente a soma.
- total_cost = material_cost + machine_cost.
- unit_cost = total_cost / good, ou null se good for zero.
- Arredondamento: metade para cima. Não acumule erro de ponto flutuante.

GET /api/machines/{id}/kpis?from=...&to=... -> 200
  {"planned_minutes","worked_minutes","rework_minutes","good","scrap","availability","performance","quality","oee"}
- Período [from, to). from deve ser menor que to: 422.
- planned_minutes: minutos de turno dentro do período.
- worked_minutes: minutos trabalhados dentro do período, sem pausas, em sessões finished, inclusive rework e fora de turno. Uma sessão que cruza o limite conta só a parte interna.
- rework_minutes: a parte de worked_minutes que veio de rework.
- good e scrap: das sessões com finished_at no período.
- availability = worked_minutes / planned_minutes
- performance = soma de (good + scrap) * minutes_per_unit das sessões com finished_at no período / (worked_minutes - rework_minutes)
- quality = good / (good + scrap)
- oee = produto dos três, antes de arredondar.
- Divisor zero resulta em null; oee é null se algum fator for null.
- Os quatro índices têm 4 casas, metade para cima, sem limite em 1.

=== M8. IMPORTAÇÃO E RELATÓRIO ===

POST /api/import/products, corpo text/csv -> 201 {"imported":N}
- UTF-8, com ou sem BOM. Separador ";". Aspas no padrão CSV. LF ou CRLF. Não há quebra de linha dentro de campo.
- Cabeçalho exato: sku;name;type;unit_cost
- unit_cost em reais: sem centavos ou com exatamente duas casas após a vírgula; ponto de milhar opcional, mas correto se usado. Exemplos: 12 | 12,50 | 1234,56 | 1.234,56. Vazio para made.
- Aplicam-se as regras de M1. Tudo ou nada.
- Erro: 422 {"error":"INVALID_CSV","lines":[{"line","code"}]}, com todas as linhas erradas, em ordem, uma entrada por linha.
  - code INVALID_FIELD: campo ou número de colunas inválido. Tem prioridade.
  - code DUPLICATE_SKU: sku já cadastrado ou presente em linha anterior.
- line é o número físico, com o cabeçalho na linha 1. Linhas vazias são ignoradas, mas contam. Cabeçalho errado: somente a linha 1, com INVALID_FIELD. Só cabeçalho: imported 0.

GET /api/reports/orders.csv?status=... -> 200 text/csv; charset=utf-8
- status é opcional; valor desconhecido: 422.
- Separador ";", LF, aspas quando necessário, ordem de id.
- Cabeçalho: id;sku;quantity;status;good;scrap;due
- sku iniciado por =, +, - ou @ recebe um apóstrofo antes, para não virar fórmula na planilha.

# Decisões de implementação

Geral
- Um id não numérico na URL dá 404. Todas as validações 422 (inclusive as que dependem do banco, como id do corpo inexistente, produto raw/made errado, `at` anterior ao último evento) vêm antes de qualquer 409.
- Inteiro JSON como 1.0 é 422. Campo opcional, exceto unit_cost de made, enviado como null é 422 (rework, unit_cost de receipts). Chaves desconhecidas são ignoradas.
- POST sem corpo definido (release, cancel, block, unblock) ignora o corpo.
- Nada de recursão ou custo exponencial em estruturas profundas ou em losango.

M1/M2
- Autoreferência na estrutura é BOM_CYCLE (409), não 422. Componente inexistente é 422.
- version ou quantity não inteiros na query: 422. version inteira inexistente: 404. quantity ausente ou < 1: 422.
- Código de lote é comparado exatamente (após aparar).

M4/M6
- Sessão já encerrada com `at` anterior ao seu finished_at: 422 antes do 409. Idem good/scrap diferentes de zero em rework.
- Reverse também aplica REVERSAL_BLOCKED a sessões de rework.
- Seriais não são materializados: existem se n <= quantidade boa da ordem done e se a grafia for exatamente a canônica ("OP-12-1" e "OP-012-0001" dão 404). Ajuste de estoque não altera os seriais.
- where-used não inclui os seriais do próprio lote, só os de ordens que o consumiram, direta ou indiretamente.

M5/M7
- Minutos de turno são tratados como intervalos numa semana circular de 10080 minutos. planned_minutes é calculado em forma fechada (semanas inteiras + resto), sem iterar o período.
- Aritmética exata com int/Fraction; nunca float antes do valor final.

M8
- Linhas são separadas só por LF, com um CR final removido. Linha vazia = zero caracteres. UTF-8 inválido numa linha: INVALID_FIELD naquela linha. Aspas soltas, não fechadas ou seguidas de lixo: INVALID_FIELD.
- unit_cost: `\d+` ou `[1-9]\d{0,2}(\.\d{3})+`, mais `(,\d{2})?`, só dígitos ASCII. type e unit_cost não são aparados.
- O sku de uma linha com 4 colunas conta como "presente em linha anterior" mesmo que ela tenha outro campo inválido.
