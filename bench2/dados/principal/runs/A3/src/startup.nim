## Ponto de entrada próprio, sem a inicialização da libc nem a do runtime do Nim.
##
## O programa só precisa de meia dúzia de chamadas de sistema. Entrando direto por
## `_start`, o ligador descarta stdio, locale, malloc etc.: o executável estático cai
## de ~880 KiB para algumas páginas, e todas elas contam no pico de memória.
## Consequências: nada aqui pode usar strings, seqs, exceções ou IFUNCs da libc
## (memcpy/memset), e globais precisam de valor atribuído explicitamente.
import rowio

{.passC: "-ffunction-sections -fdata-sections -fno-tree-loop-distribute-patterns -fno-pie".}
{.passL: "-static -no-pie -nostartfiles -Wl,--gc-sections -Wl,--build-id=none -Wl,-z,norelro -Wl,-z,noseparate-code".}

# system.nim cita estas funções só em código que nunca é alcançado (e que
# --gc-sections remove); resolvê-las aqui evita que arrastem stdio/malloc da libc.
{.passL: "-Wl,--defsym=calloc=0,--defsym=realloc=0,--defsym=free=0,--defsym=exit=0,--defsym=raise=0,--defsym=signal=0".}
{.passL: "-Wl,--defsym=fflush=0,--defsym=fwrite=0,--defsym=stderr=0,--defsym=memcpy=0,--defsym=memset=0,--defsym=strlen=0".}

const ARCH_SET_FS = 0x1002

var
  SYS_arch_prctl {.importc, header: "<sys/syscall.h>".}: clong
  threadBlock {.align: 64.}: array[64, int]     # errno e afins ficam logo abaixo de fs

proc syscall(n: clong): clong {.importc, varargs, header: "<unistd.h>".}

template runAsProgram*(body: proc () {.nimcall.}) =
  ## O módulo chamador precisa de localPassC "-mincoming-stack-boundary=3": o núcleo entra com a
  ## pilha alinhada a 16, não a 16+8 como numa chamada comum.
  proc start() {.exportc: "_start", noreturn.} =
    let fs = addr threadBlock[48]
    fs[] = cast[int](fs)
    discard syscall(SYS_arch_prctl, clong(ARCH_SET_FS), fs)
    body()
    finish(0)
