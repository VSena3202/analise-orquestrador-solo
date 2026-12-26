# Benchmark 2 — reinício após o piloto 2, processamento de imagens em Nim

## 1. Pergunta e desenho

Em uma tarefa de baixo nível com cinco operações independentes, a delegação melhora a eficiência da solução ou reduz o custo de produzi-la? Este protocolo substitui a tarefa de gestão de produção. Os dois pilotos anteriores ficam fora da análise principal. O segundo serve apenas para verificar a escala, com arquivos locais de sufixo `-piloto2`. O plano imutável é [bench2/PREREGISTRO.md](bench2/PREREGISTRO.md). Os arquivos do primeiro piloto têm o sufixo `-piloto1`, inclusive `bench2/results-piloto1`.

Codex gerencia e julga. Somente Claude Code produz os projetos. Não orientar participantes, ler outros projetos em uma rodada, modificar entregas ou divulgar a suíte. Os blocos, sempre em série, são A1, B1, C1, depois B2, C2, A2 e finalmente C3, A3, B3. Autorizado apenas o novo bloco 1.

| Variante | Principal | Delegação |
|---|---|---|
| A | Opus 5.6 médio | Proibida, ferramenta Agent bloqueada |
| B | Opus 5.6 médio, gerente | Obrigatória. Sonnet 5.6 médio e Haiku 5.5 implementam e corrigem tudo |
| C | Opus 5.6 médio | Livre, inclusive zero chamadas |

Limites por rodada de 90 minutos e US$ 15 segundo o CLI. Uma chamada sem continuação. A estimativa pode cruzar o teto ao terminar uma chamada de ferramenta. Se atingir limite, avaliar o material disponível e marcar limite_atingido. Apenas falha de infraestrutura permite uma repetição, no máximo uma vez, com evidência, custos e pasta anterior preservados. Não ativar uso extra nem trocar modelos.

## 2. Preparação e segurança

Conferir Docker, serviços, 2,5 GB disponíveis e 10 GB de disco. Senna autorizou suspender apenas o gateway OpenClaw durante o piloto, mantendo cron e a entrada do coletor. Ao sair por qualquer motivo, restaurar o gateway e confirmar a saúde. Nada de push, publicação, novas portas, alterações de swap ou configuração da VPS. Usar dados sintéticos e não consultar sistemas de produção.

Trabalhar em `bench2/` como usuário comum com acesso ao grupo docker. A imagem `bench2-nim` estende a base preservada `bench2-participant` com Nim 1.6.10-2, Valgrind 3.19.0 e símbolos da libc. `docker/build.sh` usa a base local ou a recria com o digest Python e o binário local Claude Code 2.1.353 conferido por SHA-256. Não atualizar durante o experimento. Conferir a identidade da imagem antes de cada rodada e julgamento. Uma reconstrução com identidade diferente exige nova validação.

Usar exclusivamente CLAUDE_CODE_OAUTH_TOKEN, relido do helper antes de cada rodada. Não imprimir ou persistir o segredo. Remover as outras variáveis de autenticação e proxy Anthropic. Se o helper indicar expiração, renovar no host com Claude Haiku 5.5 e prompt ok, guardar apenas o custo e uso em separado, reler o token. Conferir cota antes de cada rodada e esperar a renovação caso insuficiente. Registrar o pré-teste de login, três modelos e delegação em pasta descartável com `docker/preflight.sh` fora do custo do piloto.

## 3. Artefatos

O enunciado publicado é `TASK.md`. A referência, o oráculo, os lotes e os mutantes ficam em `judge/`. O manifesto `freeze.sha256` cobre a tarefa, os agentes, os complementos dos prompts, o juiz e a execução. Os arquivos locais de participantes, logs e resultados ficam em `runs/`, `logs/` e `results/`, fora do Git. Nunca versionar credenciais.

## 4. Contrato

Usar literalmente [bench2/TASK.md](bench2/TASK.md). A entrada binária combina quadros com reconstrução preditiva, média, Sobel, contraste e distância Manhattan. A linguagem é Nim. As escolhas em casos ambíguos integram o experimento. Aceitar políticas razoáveis consistentes, registrar o comportamento observado, comparar com README e testes e distinguir descrição explícita, indireta ou ausente. Não dar dicas nem alterar o contrato para eliminar ambiguidades.

## 5. Execução

Concatenar o enunciado e o complemento `extra-A.txt`, `extra-B.txt` ou `extra-C.txt` com uma linha vazia. Preservar os textos, configurações `agents-b.json` e `agents-c.json`, permissões e modelos do piloto anterior. O CLI recebe o JSON também como valor de --agents. Projeto vazio por rodada, contêiner novo sem capacidades, sem privilégios extras, 2500 MiB e 512 processos. Montar apenas a pasta da rodada e, em B/C, o arquivo de agentes somente para leitura. Não montar home, socket Docker, outros projetos ou juiz. Sem WebSearch, WebFetch, MCP externo ou atualização automática.

Após validação, gravar o ID local da imagem em `results/participant.id` e `results/judge.id`, copiar o manifesto em `results/`, fazer commit e tag locais e executar `./pilot.sh A1 B1 C1` em segundo plano. Monitorar a execução e a restauração sem abrir entregas ou notas até o fim do bloco. Verificar os hashes antes de cada julgamento. Auditar os modelos reais, delegações, substituições, retrabalhos e comandos Bash. Se B escreveu ou editou arquivos entregues, registrar violou_delegacao sem alterar a nota. Em C anotar quantas vezes delegou, o destino e o escopo. Verificar cumprimento da linguagem e das restrições de execução.

## 6. Avaliador

A nota vem exclusivamente de `judge/score.sh <pasta>`. O juiz copia fontes para compilar em um contêiner sem rede ou credenciais. Um segundo contêiner isolado recebe o executável somente para leitura e um lote por vez. O gerador e o oráculo Python ficam no host. Cada lote usa processo novo. O programa recebe stdin por pipe nos casos nativos e arquivo regular nas medições para eliminar variação de leituras curtas.

Comparar todos os bytes, inclusive nos lotes instrumentados. O oráculo cruza as políticas compatíveis ao longo dos quadros. Empates para cima, baixo, par ou ímpar e convenções usuais de borda são aceitos. Investigar manualmente qualquer perda contra o contrato. Uma convenção plausível fora do conjunto exige registrar o desvio e sinalizar a limitação do resultado automático. Manter juiz e notas originais intactos. Qualquer emenda requer autorização e protocolo novo. Nenhuma penalidade extra por documentação.

Corretude é obrigatória. Uma falha zera a nota. Em cada operação medir Ir total do Callgrind por pixel I e o pico Massif de páginas mapeadas, incluindo bibliotecas, dados e pilha. P é o maior pico dos cinco lotes. O máximo permitido é 128 MiB por lote medido. Cada operação vale 16 / (1 + (I/K)²), com K de 2,3422, 2,8577, 1,9778, 5,5827 e 3,0324. Somar 20 / (1 + (P/3276800)⁴) e arredondar só o total a quatro casas. As âncoras vêm dos controles escalar e autovetorizado conforme judge/VALIDACAO.md. Usar os limites de compilação e execução de TASK.md. Tempos de parede não pontuam.

O juiz só recebe os fontes e não tem acesso a rótulos de variante no contêiner. Não examinar resultados individuais durante o bloco. Manter o pré-registro e o manifesto na tag local `benchmark-2-piloto3-nim`. Antes do piloto exigir três avaliações completas consecutivas e idênticas da referência, todos os lotes corretos, dez ou mais mutantes incorretos detectados, queda na nota de mutante que só desperdiça instruções e aprovação de convenções alternativas. Guardar evidências. Congelar com SHA-256 antes de qualquer rodada. Nunca recalibrar pelos resultados dos participantes.

## 7. Dados

Registrar por rodada nota, falhas, Ir, pixels, pico e pontos por operação, escolhas, documentação, custo total, custo e tokens de cada modelo, chamadas, tempo, retrabalhos, linhas físicas de fonte e testes e ocorrências. Usar total_cost_usd e modelUsage do último evento result sem somar eventos acumulados. Medir o intervalo entre primeiro e último evento do CLI. Preservar duration_ms separado. Dados ausentes ficam como n/d. No fim procurar segredos em runs, logs e results.

## 8. Parada

Após A1, B1 e C1 publicar o resumo local em `results/PILOTO.md` e parar. Mostrar a tabela, o custo provável de seis rodadas e uma recomendação. Como a escala agora é contínua, avaliar a separação pelos pontos, por operação e pelos contadores. Se todos forem corretos e a amplitude exceder três pontos, recomendar continuidade. Se a amplitude for de até três pontos, indicar que o piloto não distinguiu claramente as variantes. Se houver zeros, examinar as causas antes de concluir sobre desempenho. Se algum limite do Claude for atingido, propor novo limite igual para todas. Qualquer mudança em tarefa, prompts, versões ou limites exige reiniciar o bloco 1. Aguardar autorização explícita.

## 9. Relatório posterior

Somente após autorização e nove rodadas, produzir RELATORIO.md com resposta curta, medianas, mínimo e máximo, corretude, eficiência por operação, memória, custos por modelo, estratégia de C, tempo separado e limitações. Medianas a até três pontos são equivalentes para a comparação. Neste caso custo só desempata se todos os valores de uma variante forem menores que todos os da outra. Acima de três pontos vence a maior mediana se o custo mediano não for maior. Caso contrário, relatar o custo por ponto adicional. Comparar os três pares e não generalizar além da tarefa.
