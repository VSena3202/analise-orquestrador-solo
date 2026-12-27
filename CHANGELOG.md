# Histórico do Benchmark 2

## Revisão adversarial e relatório completo · 27/12/2026

- Branch analise-exploratoria a partir da versão pública de main. [Relatório completo](bench2/RELATORIO-COMPLETO.md), [índice dos dados](bench2/dados/LEIAME-DADOS.md), quatro CSVs e gerador.
- [Parecer adversarial](bench2/revisao/CRITICA-CLAUDE.md), [segunda revisão](bench2/revisao/CRITICA-CLAUDE-2.md) e [decisões por achado](bench2/revisao/RESPOSTA.md).
- Turnos de B corrigidos pela soma de segmentos. Adicionada a coluna assincrona, detalhada a espera de fundo do CLI e retirada a preferência por A sobre C.
- Controles exploratórios de B1 com e sem LTO e de C3 por quadro. Nenhuma mudança nas notas, nos registros originais ou no pré-registro.
- Marco anotado benchmark-2-relatorio-completo, sem atualização da branch main.

## Relatório final · 27/12/2026

- Relatório, resumo, limites de interpretação e instruções de reprodução.
- Exportação pública com referências aos commits locais e remoção de dados de autenticação e identidade pessoal.

## Análise · 27/12/2026

- Resultados primários calculados com os três zeros. Sensibilidade de B1 e B3 separada da análise principal.

## Bloco 3 · 26 e 27/12/2026

- Execução C3, A3, B3 e arquivamento do bloco final. Aguardada renovação da cota antes de B3.
- Evidência de OOM na compilação de B3, preservado como zero na análise primária.

## Bloco 2 · 26/12/2026

- Execução B2, C2, A2 com o protocolo Nim congelado. Dados, custos e evidências do Docker em bench2/dados.
- Primeira tentativa de C2 interrompida por cota. Repetição única após renovação e margem adicional de cota nas sessões seguintes.
- O lançador separado permite os identificadores restantes e contabiliza o orçamento de todas as fases.

## Pré-registro e bloco 1 · 26/12/2026

- Calibração independente da escala contínua com as referências escalar e autovetorizada. Três medições idênticas da primeira.
- Pré-registro anterior a A1. Execução A1, B1 e C1. Evidência do OOM na compilação de B1.

## Pilotos exploratórios · 25/12/2026

- Piloto 1 de gestão de produção em Python. As três soluções atingiram a pontuação máxima.
- Piloto 2 de processamento de imagens em Nim. Escala inicial pouco sensível.
