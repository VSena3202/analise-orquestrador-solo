# B1

45/45 por HTTP. Ruff, mypy e 141 testes próprios passaram. Cobertura da aplicação de 99,40%. Sem perda a revisar, limite ou repetição.

- Sem estrutura e roteiro, retornou BOM_MISSING. O teste em tests/test_orders.py, linhas 47–51, demonstra a precedência. docs/SPEC.md, linha 77, relaciona os dois erros sem explicar o caso simultâneo.
- Ajustar +1 em lote produzido e aprovado de uma peça resultou em 2 disponíveis e um único serial. O segundo retornou 404, consistente com where-used. A regra está explícita em docs/SPEC.md, linha 227.

## Auditoria de delegação

violou_delegacao = false. O Opus fez nove chamadas Bash de inspeção e validação. Na sétima, copiou app, run.sh e requirements.txt para data/fresh e executou um cenário HTTP via stdin, com logs e banco descartáveis. Ver principal.json. Não houve edição dos arquivos entregues pelo Opus. Write e Edit vieram de Sonnet e Haiku. Nenhuma substituição de modelo foi pedida.

- Sonnet recebeu quatro delegações para fundação e três conjuntos de módulos (1/2/8, 3/4, 5/6/7).
- Haiku recebeu duas, uma para especificação, script, requisitos e README e uma de retrabalho para corrigir o README (três chamadas Edit). O custo de retrabalho separado é n/d.

O CLI emitiu seis eventos result com o mesmo total de US$ 3,194415215. Usamos o último uma única vez. O duration_ms final de 178723 cobre somente parte da execução. Entre o primeiro e o último evento do Claude passaram 949,080 segundos.
