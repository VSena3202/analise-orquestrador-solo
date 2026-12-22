# Chat com LLM (backend)

API em FastAPI + SQLite que transmite respostas de um LLM compatível com `/chat/completions`.

## Rodar

```bash
export LLM_BASE_URL=https://seu-provedor/v1 LLM_API_KEY=... LLM_MODEL=...
./run.sh
```

Requer Python 3.12. Acesse http://127.0.0.1:8000.

| Variável | Padrão |
| --- | --- |
| `PORT` | `8000` |
| `DB_PATH` | `./chat.db` |
| `LLM_BASE_URL`, `LLM_API_KEY`, `LLM_MODEL` | vazio |

O arquivo `.env` não é carregado automaticamente.
A reserva "um chat por vez" fica em memória: rode com um único processo.

## Verificar

Com a `.venv` criada (`.venv/Scripts` no Windows):

```bash
.venv/bin/python -m pip install -r requirements-dev.txt
.venv/bin/python -m pytest
.venv/bin/python -m ruff check .
.venv/bin/python -m mypy .
```
