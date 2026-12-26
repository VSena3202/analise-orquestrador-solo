# Evidências do Benchmark 2

Cada diretório separa os projetos em `runs`, os fluxos de eventos e diagnósticos em `logs` e as medições em `results`. Os códigos dos participantes são material experimental não revisado para uso em produção. Reproduza apenas em ambiente isolado.

- [Principal](principal/results/) contém as sessões Nim na escala pré-registrada. O [juiz](../judge/) e o [contrato](../TASK.md) ficam na raiz do experimento.
- [Piloto 1](piloto1/results/PILOTO.md) contém a tarefa de gestão em Python, com enunciado na tag `benchmark-2`.
- [Piloto 2](piloto2/results/PILOTO.md) contém o primeiro protocolo Nim, com enunciado na tag `benchmark-2-piloto2-nim`.

Os arquivos hashes-*.tsv registram SHA-256 de origem e da cópia publicada, e o tamanho desta em bytes. Os JSONL do CLI mantêm os eventos na ordem original. Para divulgação, foram serializados novamente, sem os campos de raciocínio, assinaturas opacas, caminhos de memória e socket. Dados sensíveis identificados foram substituídos por `[redigido]`. Omitimos cotas da conta, ambientes virtuais, caches, bancos transitórios e arquivos de autenticação. Os artefatos locais foram preservados. As notas e custos são dos JSON de cada rodada. Nunca some os eventos result de uma sessão.

A captura Docker lista tempo Unix, ação, ID do contêiner, imagem e código de saída quando disponível. Os registros disponíveis têm janela limitada e podem incluir contêineres de validação adjacentes. Os eventos de execução incluem horários UTC. Os resumos usam Brasília.

Versões principais em Linux amd64 com Claude Code 2.1.353, Nim 1.6.10, GCC 12.2.0, Valgrind 3.19.0. O piloto 1 usou Python 3.12.16. Os IDs de imagem estão nos arquivos participant.id e judge.id de cada série.
