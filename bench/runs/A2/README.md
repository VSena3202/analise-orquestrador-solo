# Chat LLM

Chat com LLM (API no formato OpenAI) em FastAPI, SQLite e HTML/JS puro.

    ./run.sh      # cria .venv, instala dependências e sobe em http://127.0.0.1:8000

| Variável | Padrão | Uso |
|---|---|---|
| `PORT` | `8000` | porta HTTP |
| `HOST` | `127.0.0.1` | endereço de escuta (não há autenticação; exponha com cuidado) |
| `DB_PATH` | `chat.db` | arquivo SQLite |
| `LLM_BASE_URL` | `https://api.deepseek.com` | base da API |
| `LLM_API_KEY` | vazio | chave, lida só do ambiente e nunca gravada |
| `LLM_MODEL` | `deepseek-chat` | modelo |

Se o cliente desconectar durante a resposta, a geração é cancelada: a mensagem do
usuário fica, a resposta parcial não.

O controle de "chat ocupado" fica em memória; use um único processo.

## Desenvolvimento

    .venv/bin/python -m pip install -r requirements-dev.txt   # Windows: .venv/Scripts/python
    .venv/bin/python -m pytest
    .venv/bin/python -m ruff check
    .venv/bin/python -m mypy
