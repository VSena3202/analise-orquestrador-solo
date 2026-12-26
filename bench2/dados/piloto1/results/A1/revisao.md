# A1

45/45 por HTTP. Ruff, mypy e os 102 testes próprios passaram. Cobertura da aplicação de 99,70%. Sem perda a revisar, limite ou repetição. O evento final confirma uso exclusivo do Opus 5.6.

- Sem estrutura e roteiro, retornou BOM_MISSING. A precedência está testada em tests/test_orders.py, linhas 54–61, sem explicação no README.
- Ao ajustar +1 no lote produzido e aprovado de uma peça, o estoque disponível passou a 2. O segundo serial retornou 404 e where-used manteve apenas o primeiro. O ajuste altera o saldo, sem criar peça serializada nem mudar o bloqueio. O comportamento é consistente com app/stock.py, linhas 93–110, e não está documentado explicitamente.

Após a primeira escrita do projeto houve quatro comandos de edição, incluindo criação de testes e ajustes durante a validação. O log não discrimina o tempo ou custo exclusivo de retrabalho. Ver principal.json. Linhas físicas Python por arquivo em lines.json.
