## Processador de lotes binários para câmera industrial monocromática.
##
## O executável é estático e tem ponto de entrada próprio: nem o carregador
## dinâmico nem a inicialização da libc ou do sistema Nim são executados, o que
## evita mapear cerca de 0,8 MiB que o programa não usa. Por isso nada aqui pode
## depender de heap, exceções, E/S padrão ou funções da libc além de `syscall`.
{.passC: "-O3 -mavx2 -mbmi -mpopcnt -mtune=haswell".}
{.passC: "-fno-stack-protector -fno-math-errno -fno-tree-loop-distribute-patterns".}
{.passC: "-ffunction-sections -fdata-sections -fno-asynchronous-unwind-tables".}
{.passL: "-static -nostartfiles -Wl,--gc-sections -Wl,--build-id=none".}
# O módulo system cita estas funções da libc apenas em rotinas que --gc-sections
# descarta. Defini-las como nulas evita que o ligador traga a libc inteira.
{.passL: "-Wl,--defsym=exit=0,--defsym=raise=0,--defsym=signal=0,--defsym=stderr=0".}
{.passL: "-Wl,--defsym=fflush=0,--defsym=fwrite=0,--defsym=strlen=0".}
{.passL: "-Wl,--defsym=calloc=0,--defsym=realloc=0,--defsym=free=0".}
{.passL: "-Wl,--defsym=memcpy=0,--defsym=memset=0".}
import src/[sysio, reconstrucao, suavizacao, contorno, contraste, distancia]

proc inicio() {.exportc: "_start", noreturn, raises: [],
                codegenDecl: "__attribute__((force_align_arg_pointer)) $# $#$#".} =
  ## O atributo realinha a pilha, que na entrada não segue a ABI de chamada.
  var cab {.noinit.}: array[6, uint8]
  while readFull(addr cab, 6):
    let r = int(cab[1])
    let w = int(cab[2]) or int(cab[3]) shl 8
    let h = int(cab[4]) or int(cab[5]) shl 8
    if w == 0 or h == 0: fail()
    case cab[0]
    of 1: reconstrucao(w, h)
    of 2: suavizacao(w, h, r)
    of 3: contorno(w, h)
    of 4: contraste(w, h, r)
    of 5: distancia(w, h)
    else: fail()
  quitNow(0)
