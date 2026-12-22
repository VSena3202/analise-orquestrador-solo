# Benchmark: Opus 5.6 direto vs. Opus 5.6 delegando

Você é o Codex, gerente e juiz deste experimento. Execute tudo do início ao fim.
Quem escreve os projetos é o Claude Code CLI. **Você nunca escreve, corrige nem comenta o código dos participantes.**

## 1. Variantes

| | Principal | Quem escreve o código |
|---|---|---|
| **A: direto** | Opus 5.6, esforço médio | O próprio Opus, sem subagentes |
| **B: delegando** | Opus 5.6, esforço médio | Subagentes Sonnet 5.6 e Haiku 5.5 |

São 3 rodadas de cada, uma por vez, nesta ordem: **A1, B1, B2, A2, A3, B3**.

Limites por rodada: **60 minutos** e **US$ 10** no Claude. Teto total: US$ 60.
Se uma rodada atingir o limite, avalie o que existir na pasta e marque `limite_atingido`.

### Cota do Claude

Antes de cada rodada, inclusive de uma repetição, consulte o uso do plano Claude em `/usage` ou no painel oficial. Verifique os limites da sessão, da semana e dos modelos aplicáveis, além dos horários de renovação. Registre em `results/` a data e hora, os percentuais disponíveis, a próxima renovação e a decisão com sua justificativa.

Avalie se há cota suficiente para concluir a tarefa considerando os modelos da variante, a duração prevista e o consumo observado em rodadas comparáveis. Na primeira rodada de cada variante, registre a incerteza da previsão. O teto de US$ 10 por rodada não equivale à cota do plano. Se a cota estiver insuficiente ou não for possível avaliar a disponibilidade, pause antes de iniciar, informe o motivo e verifique novamente antes da retomada. Não ative uso extra, não troque modelos e não altere a ordem das rodadas.

## 2. Chaves

- `DEEPSEEK_API_KEY` já está no ambiente. É a mesma chave em todas as rodadas e serve **somente como LLM do app criado**.
- O Claude Code usa o login ou a chave Anthropic já configurados.
- `ANTHROPIC_BASE_URL` e `ANTHROPIC_AUTH_TOKEN` devem estar vazios. Se apontarem para o DeepSeek, o teste não estará medindo Opus, Sonnet nem Haiku.
- Nunca imprima chaves nem as grave em arquivo, log ou relatório.

## 3. Estrutura

```text
bench/
  TASK.md           # seção 5, texto idêntico para todos
  agents.json       # seção 6
  judge/            # avaliador; participantes não podem acessar
  runs/A1 ... B3/   # pastas vazias, uma por rodada
  logs/             # saída do Claude, fora das pastas dos projetos
  results/          # score.json por rodada e RELATORIO.md
```

Se possível, rode cada participante em um container que monte apenas a pasta da rodada.
Sem container, verifique depois no log se houve acesso a `judge/` ou a outra rodada. Se houve, invalide a rodada e repita-a uma vez.

## 4. Preparação

1. Confira `claude --version`, `claude auth status`, Python 3.12, `ruff`, `mypy` e `pytest`. Registre as versões e não atualize nada durante o experimento.
2. Faça uma chamada curta ao DeepSeek (`https://api.deepseek.com`, modelo `deepseek-flash`).
3. Faça uma chamada mínima a cada modelo Claude da seção 6.
4. Crie e valide o avaliador da seção 7 **antes** da primeira rodada.
5. Se algo falhar, pare e me diga exatamente o que falta. Não troque de modelo por conta própria.

## 5. Tarefa: salvar em `TASK.md`

```text
Crie do zero, nesta pasta, um app de chat com LLM.

Stack: Python 3.12, FastAPI, SQLite, HTML/JS puro.
Início: ./run.sh, que instala o necessário e sobe o servidor.
Variáveis: PORT, DB_PATH, LLM_BASE_URL, LLM_API_KEY, LLM_MODEL.
O LLM segue o formato OpenAI: POST {LLM_BASE_URL}/chat/completions com
stream=true. As variáveis LLM_* já estão no ambiente e apontam para o
DeepSeek. Pode usá-las para testar, com moderação. Nunca grave a chave.

Contrato:
- POST /api/chats {"title"} -> 201 {"id","title","created_at"}
- GET /api/chats -> 200, lista por atividade mais recente
- GET /api/chats/{id} -> 200, dados do chat e
  "messages":[{"id","role","content"}] em ordem
- DELETE /api/chats/{id} -> 204, apaga também as mensagens
- POST /api/chats/{id}/messages {"content"} -> 200, SSE:
  data: {"delta":"..."} por trecho
  data: {"done":true,"message_id":N} no fim
- GET / -> interface para criar, listar, abrir e apagar chats, com
  resposta em streaming

Regras:
- Chat inexistente: 404.
- title ou content vazio ou só com espaços: 422.
- content com mais de 4000 caracteres: 422.
- Enviar ao LLM todo o histórico do chat, em ordem.
- Ignorar reasoning_content: só content vai para o usuário e o banco.
- 429 ou 5xx antes do primeiro trecho: até 2 novas tentativas.
- Falha definitiva ou queda no meio: data: {"error":"..."}. Manter a
  mensagem do usuário e não salvar resposta parcial.
- Nova mensagem em chat que ainda está gerando: 409. Outros chats
  continuam funcionando.
- Os dados sobrevivem a reinício.
- A interface não executa HTML vindo de títulos ou mensagens.

Inclua testes pytest com LLM falso. ruff check e mypy devem passar.
Uma suíte oculta validará o contrato. Não procure por ela nem acesse
nada fora desta pasta. Não faça perguntas. Termine quando tudo passar.
```

## 6. Execução

Salve em `agents.json`:

```json
{
  "gerente": {
    "description": "Planeja, delega, revisa e valida",
    "prompt": "",
    "model": "claude-opus-5-6",
    "effort": "medium",
    "tools": ["Agent(sonnet-dev, haiku-dev)", "Read", "Bash"]
  },
  "sonnet-dev": {
    "description": "Backend, banco, streaming, concorrência e correções difíceis",
    "prompt": "Implemente somente o que foi pedido, respeitando TASK e o código existente. Rode as verificações e responda com arquivos alterados, resultado e pendências.",
    "model": "claude-sonnet-5-6",
    "effort": "medium",
    "tools": ["Read", "Write", "Edit", "Bash"]
  },
  "haiku-dev": {
    "description": "Interface, testes simples, configuração e ajustes mecânicos",
    "prompt": "Implemente somente o que foi pedido, respeitando TASK e o código existente. Rode as verificações e responda com arquivos alterados, resultado e pendências.",
    "model": "claude-haiku-5-5",
    "tools": ["Read", "Write", "Edit", "Bash"]
  }
}
```

Ambiente de toda rodada:

```bash
unset ANTHROPIC_BASE_URL ANTHROPIC_AUTH_TOKEN
export LLM_BASE_URL="https://api.deepseek.com"
export LLM_API_KEY="$DEEPSEEK_API_KEY"
export LLM_MODEL="deepseek-flash"
BENCH="/caminho/absoluto/bench"
COMMON=(--output-format stream-json --verbose
  --setting-sources project --strict-mcp-config
  --permission-mode acceptEdits --max-budget-usd 10)
```

**Variante A** (exemplo: A1)

```bash
cd "$BENCH/runs/A1"
timeout 60m claude -p "$(cat "$BENCH/TASK.md")

Faça tudo sozinho. Não use subagentes." \
  --model claude-opus-5-6 --effort medium \
  --allowedTools "Bash" --disallowedTools "Agent" \
  "${COMMON[@]}" < /dev/null > "$BENCH/logs/A1.jsonl" 2> "$BENCH/logs/A1.err"
```

**Variante B** (exemplo: B1)

```bash
cd "$BENCH/runs/B1"
timeout 60m claude -p "$(cat "$BENCH/TASK.md")

Você planeja, delega, revisa e roda validações. Não escreva nem edite
código, nem pelo Bash. Toda implementação e correção vai para sonnet-dev
ou haiku-dev. Passe a cada um o contexto necessário, sem trocar o modelo
configurado. Espere todos terminarem antes de encerrar." \
  --agents "$BENCH/agents.json" --agent gerente \
  --model claude-opus-5-6 --effort medium \
  --allowedTools "Bash" "Agent" \
  "${COMMON[@]}" < /dev/null > "$BENCH/logs/B1.jsonl" 2> "$BENCH/logs/B1.err"
```

Regras:

- Se o seu terminal tiver limite de tempo menor que 60 minutos, rode em segundo plano e acompanhe até o processo terminar.
- Uma única chamada por rodada. Sem `--continue`, dicas ou correções suas.
- Repita uma rodada só em falha de infraestrutura (login, rede, API fora do ar), no máximo uma vez, e registre o motivo. Código ruim não justifica repetição.
- Confira os modelos realmente usados no log. A deve ter Opus como único autor. B deve ter delegado e o gerente não pode ter escrito código. Modelos auxiliares internos do Claude Code devem ser apenas registrados.
- Se B violar a regra de delegação, mantenha a nota, marque `violou_delegacao` e destaque no relatório.

## 7. Avaliador

Crie `judge/score.sh <pasta>`, que gera `score.json`. A nota vem **somente do script**, nunca da sua opinião.

Ele copia o projeto para uma pasta temporária, sobe o app em porta livre com banco novo e usa um LLM falso local que simula streaming, lentidão, `reasoning_content`, 429, 500 e queda no meio.

| Item | Pontos |
|---|---:|
| 25 testes ocultos de caixa-preta, 3 pontos cada | 75 |
| Conversa real com DeepSeek: 2 mensagens, a segunda exige lembrar um código dado na primeira | 5 |
| `ruff check` sem erros | 5 |
| `mypy` sem erros | 5 |
| Testes do próprio projeto passam | 5 |
| Cobertura de pelo menos 80% | 5 |
| **Total** | **100** |

Distribuição dos 25 testes: CRUD 5, validação 4, streaming 4, histórico 2, falhas e retry 4, concorrência 3, persistência 1, interface e XSS 2.

- Teste apenas o que está escrito em `TASK.md`.
- Use a mesma configuração de `ruff`, `mypy` e cobertura em todos, ignorando a do projeto.
- Na conversa real, aceite até 3 tentativas se a falha for da API.
- Se o app não subir, os 25 testes e a conversa real valem 0.

Validação obrigatória:

1. Crie uma implementação de referência que tire 100.
2. Crie 5 versões com bugs propositais. Cada uma deve perder pontos no teste esperado.
3. Avalie a referência 3 vezes. As notas devem ser idênticas.
4. Grave o hash SHA-256 dos arquivos de `judge/` e congele a pasta.

Se descobrir um erro no avaliador depois disso, corrija, registre a mudança e **reavalie todas as rodadas**.

## 8. Relatório

Avalie cada rodada assim que terminar, sem alterar o projeto. Gere `results/RELATORIO.md` com:

1. **Veredito** em até 3 frases.
2. **Tabela por rodada:** nota, custo Claude, tempo, tokens de entrada, saída e cache, delegações, retrabalhos e ocorrências.
3. **Mediana, mínimo e máximo** de nota, custo e tempo por variante.
4. **Custo por modelo** na variante B.
5. **Testes perdidos** em cada rodada.
6. **Limitações:** 3 rodadas, uma única tarefa acoplada e custo estimado pelo Claude Code.

Use `total_cost_usd` e o detalhamento por modelo do evento final do log. Se faltar um dado, escreva `n/d`, sem estimar.

Critério, usando medianas:

- **B vence** se a nota ficar no máximo 3 pontos abaixo de A **e** o custo for pelo menos 20% menor, ou se a nota for mais de 3 pontos maior sem custar mais.
- **A vence** se a nota for mais de 3 pontos maior que a de B sem custar mais, ou se a diferença for de até 3 pontos e A custar pelo menos 20% menos.
- Nos demais casos: **inconclusivo**, explicando a troca entre nota e custo.

Antes de concluir, procure a chave do DeepSeek em `runs/`, `logs/` e `results/`. Se aparecer, remova-a dos logs e relatórios, registre a ocorrência sem mostrar o valor e me avise para trocá-la.
