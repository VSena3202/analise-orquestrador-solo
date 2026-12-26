# Gestão de produção (API)

API HTTP para uma pequena fábrica: produtos e estrutura (BOM), estoque em lotes, máquinas, roteiros e ordens de produção, apontamento de sessões, sequenciamento, qualidade com seriais e rastreabilidade, custos e indicadores (OEE). Contrato completo em [docs/SPEC.md](docs/SPEC.md).

## Como iniciar

```bash
./run.sh
```

O script cria `.venv` se necessário, instala `requirements.txt` somente quando ele muda e sobe o uvicorn com um worker.

## Variáveis

- `PORT`: porta HTTP. Padrão `8000`.
- `DB_PATH`: caminho do banco SQLite. Padrão `data/app.db` dentro da pasta do projeto. Caminhos relativos são relativos a quem chama o script.

## Testes

```bash
python3 -m venv .venv  # se ainda não existir
.venv/bin/python -m pip install -r requirements-dev.txt
.venv/bin/pytest --cov=app --cov-fail-under=80
```

## Lint e tipos

```bash
.venv/bin/ruff check --isolated --select E,F,I,B,UP --line-length 100 .
.venv/bin/mypy --config-file= --ignore-missing-imports .
```

## Estrutura

- `app/`: código da aplicação. `app/core` concentra regras comuns; os demais módulos são por domínio (produtos, estoque, produção, qualidade, relatórios etc.).
- `tests/`: testes automatizados.
- `docs/SPEC.md`: especificação da API.

## Idempotência e concorrência

- Há um único processo (`--workers 1`).
- Cada POST roda em uma transação `BEGIN IMMEDIATE`, o que serializa escritas concorrentes e impede saldo negativo ou efeito duplicado.
- Respostas 2xx de POSTs com `Idempotency-Key` são memorizadas no banco, inclusive após reinício.
