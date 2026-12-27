## Memoria de trabalho do quadro atual: uma unica regiao mmap anonima.

var
  MAP_PRIVATE {.importc, header: "<sys/mman.h>".}: cint
  MAP_ANONYMOUS {.importc, header: "<sys/mman.h>".}: cint
  PROT_READ {.importc, header: "<sys/mman.h>".}: cint
  PROT_WRITE {.importc, header: "<sys/mman.h>".}: cint
  MAP_FAILED {.importc, header: "<sys/mman.h>".}: pointer

proc c_mmap(p: pointer, n: csize_t, prot, flags, fd: cint, off: int): pointer
  {.importc: "mmap", header: "<sys/mman.h>".}
proc c_munmap(p: pointer, n: csize_t): cint {.importc: "munmap", header: "<sys/mman.h>".}

var
  base: pointer
  cap: int

proc reservar*(n: int): pointer =
  ## Regiao alinhada a pagina com pelo menos n + 64 bytes.
  ## Cada chamada devolve o MESMO bloco (nao acumula): chame uma vez por quadro
  ## com o total e subdivida. Se precisar crescer, o ponteiro anterior morre.
  ## Conteudo NAO e preservado nem zerado: pode haver RESIDUO de quadros
  ## anteriores, inclusive na folga. Uma regiao maior que o pedido e reutilizada.
  let preciso = (n + 64 + 4095) and not 4095
  if preciso > cap:
    if cap != 0 and c_munmap(base, csize_t(cap)) != 0: quit(1)
    base = c_mmap(nil, csize_t(preciso), PROT_READ or PROT_WRITE,
                  MAP_PRIVATE or MAP_ANONYMOUS, -1, 0)
    if base == MAP_FAILED: quit(1)
    cap = preciso
  return base
