# Chat com LLM (backend)

FastAPI + SQLite, com respostas em streaming (SSE). Requer Python 3.12.

```bash
./run.sh            # http://127.0.0.1:8000
PORT=9000 ./run.sh
```

Variáveis de ambiente: `LLM_BASE_URL`, `LLM_API_KEY`, `LLM_MODEL`, `PORT`, `DB_PATH` (padrão `chat.db`).

Rode com um único processo: o bloqueio de um chat em geração fica na memória.

## Desenvolvimento

```bash
.venv/Scripts/python -m pip install -r requirements-dev.txt   # Linux: .venv/bin/python
.venv/Scripts/python -m pytest -q
.venv/Scripts/python -m ruff check .
.venv/Scripts/python -m mypy .
```
