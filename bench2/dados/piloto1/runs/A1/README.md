# Gestão de produção

API JSON para produtos, estoque, ordens, apontamento, sequenciamento, qualidade,
custos e relatórios. Python 3.12, FastAPI e SQLite.

## Uso

    ./run.sh

O script cria `.venv`, instala as dependências e sobe o servidor. A lista de rotas fica em `/docs`.

| Variável  | Padrão               | Uso                                          |
|-----------|----------------------|----------------------------------------------|
| `PORT`    | `8000`               | porta HTTP                                   |
| `DB_PATH` | `data/production.db` | arquivo SQLite, criado se não existir        |
| `HOST`    | `0.0.0.0`            | interface; use `127.0.0.1` para acesso local |

A API não tem autenticação: não a exponha fora de uma rede confiável.

## Desenvolvimento

    python3.12 -m venv .venv
    .venv/bin/pip install -r requirements-dev.txt
    .venv/bin/pytest --cov
    .venv/bin/ruff check --isolated --select E,F,I,B,UP --line-length 100 .
    .venv/bin/mypy --config-file= --ignore-missing-imports .

## Organização

- `app/core.py`: rotas, transação por requisição e `Idempotency-Key`.
- `app/validation.py`, `app/clock.py`: validação de entrada; datas e turnos em minutos inteiros.
- Regras: `products`, `stock`, `machines`, `orders`, `shopfloor`, `schedule`, `quality`,
  `costs` e `reports`.

## Decisões

- As escritas são serializadas (`BEGIN IMMEDIATE`); as leituras usam WAL e não esperam por elas.
- A chave de idempotência é verificada antes de tudo. Corpos JSON equivalentes, com outra
  ordem de campos ou espaços, contam como iguais.
- O status das etapas é calculado a partir das sessões, nunca gravado.
- Inteiros acima de 2^63 - 1, inclusive em resultados a gravar, dão 422.
- No CSV, um sku conta como presente em linha anterior mesmo que aquela linha tenha erro.
