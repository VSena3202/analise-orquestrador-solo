# Gestão de produção – API

API REST em Python 3.12, FastAPI e SQLite: produtos e estruturas, estoque por lote,
ordens, apontamento, sequenciamento, qualidade, custos e relatórios.

## Uso

```bash
PORT=8000 DB_PATH=./data/producao.db ./run.sh
```

O script cria `.venv`, instala as dependências na primeira execução e sobe o servidor.
Os valores acima são os padrões. A documentação das rotas fica em `/docs`.

## Testes e verificações

```bash
.venv/bin/pip install -r requirements-dev.txt
.venv/bin/pytest --cov=app --cov-fail-under=80
.venv/bin/ruff check --isolated --select E,F,I,B,UP --line-length 100 .
.venv/bin/mypy --config-file= --ignore-missing-imports .
```

## Organização

| Módulo | Conteúdo |
| --- | --- |
| `http.py`, `main.py` | transação por requisição, idempotência e registro das rotas |
| `db.py`, `validation.py`, `timeutil.py` | esquema, validação estrita, calendário de turnos |
| `products.py`, `stock.py` | M1 e roteiro, M2 |
| `orders.py`, `sessions.py` | M3, M4 e criação do lote produzido |
| `scheduling.py`, `quality.py` | M5, M6 |
| `metrics.py`, `costs.py`, `reports.py` | M7, M8 |

## Decisões

- As requisições são serializadas, cada uma em uma transação. Um erro desfaz tudo.
- O SQLite usa WAL com `synchronous=NORMAL`: os dados resistem a reinício e queda do
  processo; uma falta de energia pode perder os últimos commits, sem corromper o banco.
- A situação das etapas é calculada a partir das sessões, nunca gravada.
- Os seriais são implícitos (1 até a quantidade produzida); só as inspeções são gravadas.
- Na idempotência, espaços e ordem das chaves do JSON não diferenciam corpos. Reusar a
  chave em outra requisição que seja, ela mesma, 404 ou 422 devolve esse erro, pela ordem
  404, 422, 409.
- `/bom?version=0` é 404 (versão inexistente); `version=abc` é 422.
- Uma simulação que passaria do ano 9999 devolve `NO_CAPACITY`.
- Na importação, um SKU em linha inválida, mas com quatro colunas, conta como já presente.
