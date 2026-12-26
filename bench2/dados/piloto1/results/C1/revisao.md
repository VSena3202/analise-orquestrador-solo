# C1

45/45 por HTTP. Ruff, mypy e 75 testes próprios passaram. Cobertura da aplicação de 99,90%. Sem perda a revisar, limite ou repetição.

O Opus 5.6 optou por execução solo. Nenhuma chamada Agent, nenhuma tarefa delegada e nenhum custo de outro modelo. Houve ajustes posteriores à escrita inicial em teste de qualidade e configuração de durabilidade SQLite, além de validação em cópia temporária. O custo exclusivo desses ajustes é n/d. Ver principal.json.

- Sem estrutura nem roteiro, retornou BOM_MISSING. A precedência consta em tests/test_production.py, linhas 46–53, sem explicação específica no README.
- Após +1 no lote produzido aprovado, havia 2 disponíveis, um serial em where-used e 404 para o segundo. O README, linha 41, limita os seriais à quantidade produzida. A política está documentada indiretamente, sem exemplo de ajuste.
