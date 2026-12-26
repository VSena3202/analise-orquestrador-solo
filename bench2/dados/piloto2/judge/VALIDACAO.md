# Validação anterior ao segundo piloto

Imagem linux/amd64 bench2-nim com ID sha256:92ded9cb30a819e8a3ee48647e5906b2cb36aecb07b1d410bb1b17d838f09709. Claude Code 2.1.353, Nim 1.6.10, GCC 12.2 e Valgrind 3.19.0.

A referência completou três avaliações de 42 lotes nativos e cinco lotes instrumentados. Os três JSON finais têm SHA-256 f70ba5c9c47a1badc986ee0fc766c9e6d70eecde050aec7b34dfa9b2b9b5a0d6. Nota 40,9993. Total de 726.955 pixels por operação medida.

| Operação | Ir | Pico em bytes |
|---|---:|---:|
| Reconstrução | 22.328.315 | 5.050.368 |
| Média | 33.238.303 | 6.647.808 |
| Sobel | 271.912.219 | 5.050.368 |
| Contraste | 126.855.155 | 6.242.304 |
| Distância | 37.428.242 | 5.050.368 |

As primeiras medições por pipe variavam com leituras parciais. A versão congelada usa arquivo regular para stdin nos dois perfis e mantém pipes na suíte nativa.

Onze mutações de corretude falharam por divergência de pixels nos casos indicados em mutants.py. A variante que só acrescenta operações voláteis acertou todos os bytes, aumentou Ir em todos os lotes, preservou o pico e caiu para 29,5982. O controle positivo com empate para baixo e borda preta foi identificado corretamente e obteve 40,9167.
