# Pré-registro do reinício em Nim · 26 de dezembro de 2026

Versão definitiva na tag local `benchmark-2-piloto3-nim`, anterior a A1. Os pilotos 1 e 2 não entram nas nove observações. Os resultados anteriores eram conhecidos no desenho da escala. A reaplicação no piloto 2 é uma verificação exploratória, sem valor de confirmação.

## Pergunta e hipóteses

A unidade é uma sessão independente do Claude Code com pasta vazia. A trabalha sem delegar, B delega a implementação e os reparos, C decide livremente. H1 prevê que dividir as cinco operações eleve a mediana da nota de B em mais de três pontos sobre A. H2 prevê que C mantenha nota a até três pontos de A com custo menor. H3 prevê maior tempo de coordenação em B, observado indiretamente por maior duração total mediana que A. Comparar também B e C sem direção prevista. Registrar a estratégia de C mesmo que coincida com A em todas as rodadas.

## Desenho e desfechos

Executar em série A1 B1 C1, B2 C2 A2, C3 A3 B3. Cada variante ocupa cada posição uma vez. Há autorização apenas para o bloco 1. Manter tarefa, complementos, modelos, imagem, versões, uma chamada, 90 minutos e US$ 15 por sessão conforme agent.md. A única edição do enunciado após o piloto 2 é a fórmula publicada. Sem dicas sobre ambiguidades.

Primário único por sessão é a nota automática entre 0 e 100. Uma falha de compilação, corretude, execução ou limite técnico da tarefa vale zero. Usar todos os bytes e políticas do oráculo congelado. Para as cinco operações, somar 16/(1+(I/K)²), I em Ir por pixel, K na ordem de TASK.md. Somar 20/(1+(P/3276800)⁴) com P em bytes do maior pico Massif. Arredondar só o total a quatro casas. Relatar também os contadores, subtotais e frequência de acerto para interpretar zeros e compensações.

Secundários por sessão incluem custo estimado em dólares e uso por modelo do último result, intervalo em segundos do primeiro evento ao result final, duration_ms em separado, número de chamadas Agent/Task, destino, escopo e retrabalho. Identificar empates na média e borda Sobel pelo comportamento. Confrontar cada escolha com README e testes, classificando a documentação em explícita, indireta ou ausente e registrando contradições. Apresentar contagens de categorias e descrição de casos. Dados ausentes ficam n/d, sem imputação. Pré-testes, renovações e tentativas inválidas ficam separados.

## Análise e decisões

Com três observações por variante, mostrar valores individuais, mediana e intervalo observado [mínimo, máximo] para nota, custos, tempos e contagens. Comparar A–B, A–C e B–C por diferenças de medianas e apresentar diferenças dentro de cada bloco para expor efeitos da ordem. Sem testes de significância, extrapolação ou inferência causal forte. Repetições da referência estimam somente ruído instrumental pela amplitude e desvio padrão amostral da nota e pela variação de Ir e pico. Não contam como sessões.

Diferença relevante exige mais de 3,0000 pontos em valor absoluto, margem prática mantida do protocolo anterior. Dentro da margem, desempatar pelo custo somente se o máximo de uma variante for menor que o mínimo da outra. Fora dela, preferir a maior mediana de nota se seu custo mediano não for maior. Se custar mais, informar dólares adicionais por ponto pela razão das diferenças de medianas. Sem excluir zeros ou reclassificar por adesão. Separar descritivamente corretude de desempenho entre soluções corretas.

Após o primeiro bloco, mostrar amplitude e tabela, custo provável de mais seis sessões pelo dobro da soma do bloco e parar. Com três acertos e amplitude acima de três, recomendar continuidade. Até três, registrar separação insuficiente. Examinar zeros antes de interpretar eficiência. Se atingir limite do Claude, avaliar o disponível, sinalizar e propor limite comum para um reinício. Mudanças de tarefa, prompts, versões ou limites exigem reinício.

## Independência

O manifesto cobre pré-registro, juiz, referências, tarefa e execução. Conferir imagem e hashes antes de cada sessão e avaliação. Compilar e executar sem rede, credenciais ou identificação de braço dentro do juiz. O operador conhece a ordem e monitora infraestrutura. Adiar leitura de notas e auditoria humana das entregas até o fim do bloco. A auditoria não muda a nota. Somente falha comprovada de infraestrutura admite uma repetição por sessão, preservando tentativa, custo e evidência. Registrar qualquer desvio em results/PILOTO.md, sem editar este arquivo nem recalibrar após a tag.
