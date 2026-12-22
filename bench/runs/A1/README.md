# Chat com LLM

`./run.sh` cria `.venv` (Python 3.12), instala as dependências e sobe o servidor em
`http://127.0.0.1:$PORT`.

| Variável | Padrão |
| --- | --- |
| `PORT` | `8000` |
| `DB_PATH` | `chat.db` |
| `LLM_BASE_URL` | `https://api.deepseek.com` |
| `LLM_API_KEY` | vazio |
| `LLM_MODEL` | `deepseek-chat` |

A chave só é lida do ambiente; nunca é gravada nem registrada em log.

## Testes

Depois de `./run.sh` ter criado o `.venv` (no Linux/macOS, `.venv/bin/python`):

    .venv/Scripts/python -m pip install -r requirements-dev.txt
    .venv/Scripts/python -m pytest
    .venv/Scripts/python -m ruff check
    .venv/Scripts/python -m mypy

## Decisões

- Fechar a página durante a geração a cancela: a mensagem do usuário fica, a resposta não.
- Apagar um chat durante a geração também a cancela.
- Só 429 e 5xx são repetidos; falhas de conexão e outros 4xx são definitivos.
- O bloqueio por chat (409) fica em memória: use um único processo do servidor.
