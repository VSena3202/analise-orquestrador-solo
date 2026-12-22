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
