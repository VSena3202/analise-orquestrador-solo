# Chat com LLM

Interface web em HTML/JS puro (sem bibliotecas nem CDN) para conversar com um modelo de linguagem, com respostas em streaming, vários chats e histórico salvo no SQLite. O backend é FastAPI e serve a interface na mesma origem.

## Como iniciar

Requisito: Python 3.12 ou superior.

- Linux e macOS:

  ```sh
  chmod +x run.sh
  ./run.sh
  ```

- Windows: use o Git Bash (ou WSL) e rode `./run.sh` na pasta do projeto.

O script cria o `.venv`, instala as dependências (apenas quando `requirements.txt` muda) e sobe o servidor. Abra <http://127.0.0.1:8000>.

## Variáveis de ambiente

| Variável      | Padrão          | Descrição                                        |
|---------------|-----------------|--------------------------------------------------|
| `PORT`        | `8000`          | Porta do servidor                                |
| `HOST`        | `127.0.0.1`     | Endereço de escuta                               |
| `DB_PATH`     | `chat.db`       | Arquivo SQLite com os chats e mensagens          |
| `LLM_BASE_URL`| (sem padrão, obrigatória) | URL base do provedor LLM                         |
| `LLM_API_KEY` | (sem padrão)    | Chave de acesso ao provedor (nunca é impressa)   |
| `LLM_MODEL`   | (sem padrão, obrigatória) | Nome do modelo usado nas respostas               |

Exemplo:

```sh
LLM_BASE_URL=https://seu-provedor.exemplo/v1 LLM_API_KEY=sua-chave LLM_MODEL=seu-modelo PORT=8080 ./run.sh
```

## Testes, lint e tipos

Rode sempre com o Python do `.venv`.

| Ferramenta | Linux / macOS                         | Windows (PowerShell ou cmd)                    |
|------------|---------------------------------------|------------------------------------------------|
| pytest     | `.venv/bin/python -m pytest`          | `.venv\Scripts\python.exe -m pytest`           |
| ruff       | `.venv/bin/python -m ruff check .`    | `.venv\Scripts\python.exe -m ruff check .`     |
| mypy       | `.venv/bin/python -m mypy .`          | `.venv\Scripts\python.exe -m mypy .`           |

## Arquivos da interface

- `app/static/index.html`: estrutura da página.
- `app/static/app.js`: lógica dos chats, envio e leitura do streaming SSE.
- `app/static/style.css`: estilos, com tema claro e escuro conforme a preferência do sistema.
