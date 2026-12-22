# Chat com LLM

FastAPI, SQLite e HTML/JS puro. Requer Python 3.12.

    ./run.sh

Cria `.venv`, instala as dependências e sobe em http://127.0.0.1:8000.

| Variável | Padrão |
| --- | --- |
| `PORT` | `8000` |
| `DB_PATH` | `chat.db` (relativo a esta pasta) |
| `LLM_BASE_URL` | `https://api.deepseek.com` |
| `LLM_API_KEY` | vazio; lida só do ambiente, nunca gravada |
| `LLM_MODEL` | `deepseek-chat` |

O servidor só escuta em `127.0.0.1`, pois não há autenticação, e deve rodar com
um único processo: o controle de chats em geração fica em memória.

Se o cliente desconectar (por exemplo, ao recarregar a página), a geração é
cancelada: a mensagem do usuário fica, a resposta parcial não.

## Verificação

    .venv/bin/python -m pip install -r requirements-dev.txt   # Windows: .venv/Scripts/python
    .venv/bin/python -m pytest
    .venv/bin/python -m ruff check .
    .venv/bin/python -m mypy
