# Benchmark 2 — piloto de 25/12/2026

**Recomendo aumentar a dificuldade antes de prosseguir.** As três variantes obtiveram 100/100. Os testes não separaram as soluções. C1 escolheu trabalhar sozinho e teve o menor custo observado. Uma rodada por variante não sustenta uma conclusão geral sobre delegação.

O piloto parou na seção 8. Se houver mudança de tarefa, prompts, limites ou versões, descartar este bloco para fins comparativos e recomeçar em A1. Nenhuma dessas mudanças foi aplicada.

## Resultados

| Rodada | Nota | HTTP | Testes próprios | Cobertura | Tempo do Claude | US$ | Delegações |
|---|---:|---:|---:|---:|---:|---:|---:|
| A1 solo | 100 | 45/45 | 102 | 99,70% | 13min49s | 2,0795 | 0 |
| B1 gerente | 100 | 45/45 | 141 | 99,40% | 15min49s | 3,1944 | 6 |
| C1 livre | 100 | 45/45 | 75 | 99,90% | 10min26s | 1,8397 | 0 |

Cada rodada passou em Ruff e mypy, recebeu 90 pontos por HTTP e 10 pelos quatro critérios de qualidade. Nenhuma perdeu pontos, atingiu limite ou precisou ser repetida. As notas vêm de judge/score.sh. O tempo usa o intervalo entre o primeiro e o último evento do Claude, sem construção da imagem ou julgamento. Em B1, o último duration_ms indicou apenas 178,723 s, enquanto o fluxo completo durou 949,080 s. Os seis eventos result de B1 repetiram o mesmo custo acumulado. Contamos uma vez, pelo último evento.

**Custo estimado do piloto de US$ 7,113575415.** Teste prévio separado de US$ 0,080905225. Total com preparação de US$ 7,194480640. O token foi relido antes de cada rodada, sem chamada paga para renovação. Se forem mantidas as condições atuais, duas repetições de cada variante custariam cerca de **US$ 14,23** pela extrapolação simples de duas vezes o piloto. Teto nominal de US$ 90 para seis rodadas. Uma tarefa mais difícil poderá alterar esse custo.

## Decisões deixadas aos participantes

O contrato permaneceu intacto. O teste M3_2 aceita os dois erros quando faltam estrutura e roteiro e exige o erro específico quando falta apenas um. O cenário adicional de ajuste registra a resposta, o saldo, o segundo serial e where-used. A documentação foi conferida à parte, sem adicionar um critério de pontuação ao contrato. A ausência de explicação foi registrada como limitação.

| Rodada | Faltam estrutura e roteiro | Evidência da precedência | Ajuste positivo em lote produzido | Documentação do ajuste |
|---|---|---|---|---|
| A1 | BOM_MISSING | Teste em tests/test_orders.py, linha 59. Sem explicação em prosa | Sem novo serial | Ausente |
| B1 | BOM_MISSING | Teste em tests/test_orders.py, linha 48. A especificação lista os dois erros sem priorizá-los | Sem novo serial | Explícita em docs/SPEC.md, linha 227 |
| C1 | BOM_MISSING | Teste em tests/test_production.py, linha 50. Sem explicação em prosa | Sem novo serial | Indireta no README, linha 41, que limita os seriais à quantidade produzida |

Nos três casos, um lote de uma peça aprovada recebeu +1, passou a ter duas unidades disponíveis e continuou desbloqueado. A consulta ao segundo serial devolveu 404 e a rastreabilidade manteve só o primeiro. O resultado é coerente com tratar o ajuste como alteração de saldo e vincular os seriais à produção original. A1 deixou essa regra sem documentação e C1 não abordou o ajuste diretamente.

## Delegação, custos e volume de código

| Rodada | Opus 5.6 (US$) | Sonnet 5.6 (US$) | Haiku 5.5 (US$) | Linhas da aplicação | Linhas de testes |
|---|---:|---:|---:|---:|---:|
| A1 | 2,0794724 | 0 | 0 | 1.828 | 931 |
| B1 | 1,6845406 | 1,4988302 | 0,011044415 | 2.113 | 1.595 |
| C1 | 1,8396878 | 0 | 0 | 1.798 | 775 |

B1 usou Sonnet quatro vezes para a base e os grupos M1/M2/M8, M3/M4 e M5/M6/M7. Haiku recebeu configuração e documentação e depois uma correção do README. O Opus gerenciou, revisou e validou. Criou uma cópia temporária de validação e não editou os arquivos do projeto entregue. Registrado violou_delegacao = false. C1 não delegou. Linhas físicas de Python são informativas.

## Validação e auditoria

A primeira verificação encontrou gravação parcial em importação inválida na referência e uma opção incompatível do comando de cobertura. A segunda execução já havia copiado a referência antiga. Após as correções, ref3.json, ref4.json e ref5.json registraram 100/100 consecutivos. Os dez mutantes foram testados individualmente e falharam no caso esperado, com perda de 2 pontos nesse caso (mutants-final.jsonl). Foram congelados 17 arquivos em freeze.sha256 antes de A1 e seus hashes foram reconferidos ao final.

As três rodadas usaram a mesma imagem bench2-participant, Python 3.12.16, Claude Code 2.1.353, OAuth, esforço médio e limites de 90 minutos e US$ 15. As cotas foram consultadas antes das rodadas. Cada rodada teve uma pasta vazia e um contêiner próprio. A avaliação usou cópias descartáveis, sem credenciais, e um banco por caso, sem publicar portas na VPS.

O gateway OpenClaw foi restaurado e a verificação de saúde confirmou a recuperação às 13h46min49s de Brasília. Cron ativo e entrada do coletor preservada. A varredura de runs, logs e results não encontrou o token nem segredos confirmados. Seis correspondências de padrão pertenciam aos binários originais de Ruff e ast_serialize, conferidos contra os hashes dos pacotes.

Em cada pasta de rodada, score.json contém os testes e as escolhas observadas. metrics.json registra custo e tokens por modelo, inclusive cache, e timing.json preserva as durações. revisao.md detalha documentação, retrabalhos e ocorrências. delegations.json, principal.json e lines.json permitem auditar chamadas e linhas por arquivo. Custos são estimativas do Claude Code.
