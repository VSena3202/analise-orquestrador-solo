## Arena unica em bss, reutilizada por todos os ops (um op por vez).
## Conteudo inicial e lixo. O bss inteiro conta no Massif: nao crie outros buffers grandes.
const TamArena* = 2 * 1024 * 1024

var memoria {.noinit, align(64).}: array[TamArena, uint8]

template arena*(): ptr UncheckedArray[uint8] =
  cast[ptr UncheckedArray[uint8]](addr memoria)

export memoria
