# Parecer adversarial sobre `bench2/RELATORIO-COMPLETO.md`

**Conflito de interesse.** Este parecer foi feito por `claude-opus-5-6`, o mesmo modelo que foi participante principal em A, B e C. Tenho viés potencial para culpar a ferramenta pelas falhas. Por isso cito linhas de log, e o achado 3 vai contra essa explicação.

**Veredito.** A aritmética está quase toda correta; achei um erro material de medida (achado 5). Os problemas sérios são de interpretação e de omissão. Caminhos sem prefixo são relativos a `bench2/`.

## Achados

1. **Crítico. O tratamento B foi truncado por um limite não publicado e contornável, e o relatório omite a solução.**
   - **Evidência:**
     - `RELATORIO-COMPLETO.md:235`, `:247` e `:259` cortam a citação do CLI sem reticências. O texto suprimido em `dados/principal/logs/B1.err:3`, `B2.err:3` e `B3.err:3` diz: "stopping them. Set CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0 to wait indefinitely".
     - A variável não aparece em nenhum documento do estudo.
     - O teto de 10 minutos não consta de `TASK.md`, `PREREGISTRO.md` nem `agent.md`, que prometem 90 minutos.
     - `B1.err` já existia às 11h03, e B2 começou às 14h02 (`bloco.log:8`, `bloco2.log:5`).
   - **Efeito:** A–B não estima "solo contra gerente". Um defeito operacional atingiu só um braço e se repetiu nos três blocos. "Limites publicados" (`:3`) é enganoso, e B2 nem falhou por limite publicado.
   - **Correção:** citar a mensagem inteira, declarar o teto como limite não publicado e pôr a ressalva na manchete. Para concluir sobre delegação, reiniciar com espera corrigida.

2. **Importante. O modo síncrono ou assíncrono explica parte do contraste com o piloto 2 e não foi relatado.**
   - **Evidência:**
     - No piloto 2, as seis delegações de B usaram `run_in_background=false`, e algumas passaram de 10 minutos sem corte.
     - Na série principal, 22 de 23 foram assíncronas: 9/9 em B1, 5/6 em B2 e 8/8 em B3.
     - O retorno da ferramenta instruía: "You will be notified automatically… respond to the user in the meantime" (`B1.jsonl:217`).
     - `RELATORIO-COMPLETO.md:79` fala só em "outras condições", e `:304` diz que a instrução de aguardar "não foi cumprida".
   - **Efeito:** o leitor pode atribuir a falha à gestão do modelo, quando ela surgiu da interação entre modo de lançamento e CLI.
   - **Correção:** tabelar o modo de cada chamada e apresentar essa hipótese como a principal para as interrupções.

3. **Importante. O diagnóstico de B1 contém uma afirmação contrariada pelo log.**
   - **Evidência:**
     - `:243` diz que o encerramento das revisões "afetou o que ficou no diretório".
     - As duas revisões trabalhavam em cópias em `/tmp` (`B1.jsonl:1239`, `:1255`, `:1304`). Não encontrei escrita em `/work` depois de iniciadas.
     - O log mostra 2.104 linhas na linha 1250, igual ao inventário final.
     - O gerente já havia compilado e medido essa versão, com 85,74 no teste próprio (`B1.jsonl:1183`).
     - B1 é a única entrega principal com `-flto` (`runs/B1/main.nim:1-2`), introduzido pelo Sonnet na base (`B1.jsonl:270`).
   - **Efeito:** o zero de B1 vem do produto integrado, não da interrupção. LTO é uma causa plausível do OOM, mas não demonstrada.
   - **Correção:** retirar a frase, citar o LTO e testar a compilação com e sem ele.

4. **Importante. O "segundo obstáculo" de B3 era um rascunho nunca compilado com sucesso pelo autor.**
   - **Evidência:**
     - O agente da operação 5 escreveu direto em `/work/op5.nim`.
     - A primeira compilação deu erro (`B3.jsonl:598`) e a segunda foi morta (`:768`).
     - A terceira estava em curso no encerramento (`:770`).
     - `RELATORIO-COMPLETO.md:7` e `:267` tratam o caso como falha de natureza distinta.
   - **Efeito:** B2 e o erro de pixels de B3 compartilham a raiz de trabalho interrompido. A manchete sobre "naturezas diferentes" exagera a independência das falhas.
   - **Correção:** separar B1 (produto integrado, OOM no juiz) de B2 e B3 (entregas inacabadas). Informar também os OOM no contêiner do participante: dois eventos em B1, sete em B3 e nenhum em A ou C.

5. **Importante. "Turnos do CLI" está errado como total de sessão em B.**
   - **Evidência:**
     - `:164-168`, `:206`, `:213` e `RELATORIO-FINAL.md:41-45` usam só o último `num_turns`.
     - Em B1 os oito resultados trazem 4, 6, 1, 1, 2, 1, 1 e 7, soma **23**, não 7.
     - Em B3 trazem 4, 6 e 2, soma **12**, não 2. B2 permanece em 8.
     - O relatório reconhece o problema análogo para `duration_ms` (`:227`), mas não para turnos.
   - **Efeito:** a mediana correta de B é 12 [8, 23], não 7 [2, 8]. A comparação com A e C mistura segmento com sessão.
   - **Correção:** somar os segmentos e atualizar relatórios, dicionário e CSVs.

6. **Importante. Custo e tempo menores em B são valores truncados, não economia demonstrada.**
   - **Evidência:**
     - O resultado final saiu cerca de 600 s após o último turno: 3.120→3.722 s, 1.065→1.666 s e 823→1.425 s.
     - B2 e B3 gastaram US$ 0,183 e 0,218 por minuto, contra 0,145 a 0,159 em A.
     - Quando B terminou o trabalho, custou mais que A: medianas de 1,26 contra 1,00 no chat, 3,19 contra 2,08 no piloto 1 e 4,69 contra 3,69 no piloto 2.
     - Mesmo assim, `RELATORIO-FINAL.md:5` afirma que exigir delegação "reduziu tempo e custo".
   - **Efeito:** há linguagem causal que `PREREGISTRO.md:19` proíbe. H3 não foi testada de forma adequada.
   - **Correção:** usar "registrou menor gasto até ser interrompido" e marcar H3 como não avaliável. Limitar o custo por ponto a uma descrição da regra planejada.

7. **Importante. As variantes diferem em mais do que "três instruções".**
   - **Evidência:**
     - `:93` diz que o mesmo Opus recebeu três instruções diferentes.
     - B roda com `--agent gerente`, prompt de agente vazio e três ferramentas (`launch.py:15`, `agents-b.json:15-21`).
     - Nos eventos `init`, A tem 22 ferramentas e C tem 23, incluindo `Monitor`. B só tem Task, Read e Bash.
     - O contexto da primeira chamada foi de cerca de 17,9 mil tokens em A, 9,9 mil em B e 20,4 mil em C.
   - **Efeito:** arquitetura se confunde com contexto inicial, ferramentas e meios de espera. A e C também não são idênticos.
   - **Correção:** publicar essa tabela e listar o confundimento em `:361`.

8. **Importante. Faltou tratar o teto do CLI como possível gatilho de reinício.**
   - **Evidência:**
     - `PREREGISTRO.md:23` manda sinalizar limite do Claude atingido e propor limite comum para um reinício.
     - `PILOTO.md:13` do bloco 1 afirma que nenhum limite de tempo ou custo foi atingido. O adendo em `:62` reconhece depois o limite interno.
     - `metrics.json` registra `limite_atingido=false` nas três sessões B.
   - **Efeito:** a regra pode ser lida como restrita a tempo e custo, mas essa decisão interpretativa não foi declarada.
   - **Correção:** registrar como desvio ou justificar por que a regra não se aplicava.

9. **Importante. A preferência por A pela "regularidade" excede a evidência.**
   - **Evidência:**
     - `:363` recomenda A pela faixa mais estreita.
     - C nunca delegou, logo há seis execuções solo na prática: 69,14, 87,45, 88,69, 88,76, 89,16 e 89,49.
     - A diferença de amplitude depende só de C3.
   - **Efeito:** com três sessões por braço, um único valor baixo cria a aparente regularidade. O critério também não foi pré-registrado.
   - **Correção:** recomendar "execução solo", sem preferir A a C, e apresentar C3 como variabilidade possível do próprio modo solo.

10. **Importante. A queda de C3 tem uma explicação localizável que o relatório deixa vaga.**
    - **Evidência:**
      - C3 usa caminho escalar para largura menor que 128 (`runs/C3/main.nim`).
      - Só um dos cinco quadros medidos por operação cumpre isso, o de 119×131 (`judge/cases.py:55-57`). São 15.589 pixels, ou 2,14% do lote.
      - No contraste, o excesso frente a C1 e C2 é de cerca de 3,2 milhões de instruções. Isso equivale a uns 207 Ir por pixel desse quadro, valor plausível para código escalar.
      - `RELATORIO-COMPLETO.md:345` não identifica o quadro.
    - **Efeito:** boa parte dos 20,35 pontos do bloco 3 pode depender de um limiar e de um quadro oculto. É inferência aritmética; não executei o código.
    - **Correção:** informar o quadro e medir Ir por quadro em análise exploratória.

11. **Menor. A recomendação de validar o limite de compilação omite que A e C também não o fizeram.**
    - **Evidência:** minha busca nos comandos de A e C não achou teste de compilação sob 1 GiB. Nenhum dos 23 pedidos do gerente menciona esse limite. `TASK.md:78` o publica apenas como "Contêiner do avaliador com 1 GiB".
    - **Efeito:** o sucesso de A e C não demonstra melhor validação desse requisito.
    - **Correção:** declarar isso e explicitar no enunciado que o limite vale para compilar.

12. **Menor. O custo tem uma assimetria de cache não descrita.**
    - **Evidência:** `modelUsage` mostra cache de 1 hora no Opus principal e de 5 minutos nos auxiliares. Os preços implícitos de escrita são 2× e 1,25× a entrada. A diferença soma US$ 0,81 a 1,00 por sessão em A e C, e US$ 0,21 a 0,28 em B.
    - **Efeito:** parte da diferença de custo vem da política do CLI. O sinal de A–B não muda.
    - **Correção:** acrescentar a nota e uma sensibilidade de custo.

13. **Menor. A declaração de conflito de interesse está incompleta.**
    - **Evidência:** `:372` informa que Codex construiu, operou e analisou. `:378` diz que o revisor é da mesma família dos participantes. Falta dizer que Codex é de um fornecedor concorrente e que o revisor pode ser o mesmo modelo.
    - **Efeito:** os vieses possíveis têm direções opostas e o leitor não consegue ponderá-los.
    - **Correção:** nomear modelos e fornecedores de cada papel e buscar revisão humana externa.

## Interpretações alternativas

- **Espera do CLI:** explica bem B2 e o rascunho da operação 5 em B3. Não explica o zero de B1.
- **Decisão de engenharia da equipe:** é a leitura mais direta para B1.
- **Concorrência de compiladores:** é compatível com os OOM no contêiner de desenvolvimento, sem efeito quantificável.
- **Incapacidade geral de delegar:** não é sustentada. B entregou soluções corretas nos dois pilotos e no chat.

## Cobertura

**Recalculado e conferido, sem outras divergências:**
- **Sessões:** custos, tempos e delegações das nove principais, dos seis pilotos e da C2 interrompida, a partir dos JSONL.
- **Notas e escala:** notas, medianas, diferenças, coeficientes K, reescala do piloto 2, três referências idênticas, 11 mutantes e dois controles.
- **Falhas e volume:** 18/42, 42/42 e 39/42 lotes, 12 agentes interrompidos, linhas de código e testes, e eventos OOM.
- **Pilotos e chat:** 102, 141 e 75 testes, coberturas, notas, custos e tempos.
- **Orçamento:** US$ 99,5683, com saldo de US$ 50,43.
- **Tabelas e integridade:** os 17 arquivos derivados, regenerados em memória, são idênticos aos publicados. Os 30 hashes do manifesto público conferem, e três diferem do original, como o README declara.

**Não verificável nesta árvore:**
- Anterioridade do pré-registro, tags, commits e autorizações, porque não há histórico Git.
- Ordem das sessões do chat, cotas, ausência de renovação paga e estado dos serviços.
- Saídas brutas de Callgrind e Massif, que não foram arquivadas. Conferi só os contadores salvos.
- Preços oficiais e identidade dos modelos no provedor. Os custos de Opus e Sonnet são coerentes com preços lineares por token.
- Raciocínio dos modelos, removido dos logs.

Não reexecutei o juiz nem programas de participantes.

## Isso muda a conclusão?

**Os resultados primários não mudam:** A 3/3, B 0/3, C 3/3, com A e C inconclusivos pela regra planejada.

**A interpretação deve mudar.** O estudo não mostra que delegar economiza tempo ou dinheiro, nem que gerenciar modelos menores piora o código. Mostra que esta configuração de B, com lançamento assíncrono e teto de espera não publicado, não entregou nenhuma solução válida em três tentativas. A preferência por A sobre C deve ser retirada.