## Partida mínima e chamadas de sistema.
##
## O processo só precisa de read/write/mmap. Entrar direto por `_start` dispensa
## a inicialização da libc (locale, iconv, stdio, heap), que sozinha mapearia
## perto de 1 MiB. Consequências, todas tratadas aqui:
##  * NimMain não roda: nenhum módulo pode depender de inicialização global;
##  * memset/memcpy da libc dependem de relocação feita na partida: há versões
##    próprias, e o único símbolo ligado da libc é `syscall`;
##  * errno vive em TLS: um bloco estático zerado serve de TLS.
{.passL: "-static -nostartfiles -Wl,--gc-sections -Wl,--build-id=none -s".}
# O módulo system cita estas funções em rotinas que aqui são inalcançáveis e que
# o ligador descarta; anular os símbolos evita arrastar stdio e malloc junto.
{.passL: "-Wl,--defsym=signal=0,--defsym=raise=0,--defsym=exit=0,--defsym=stderr=0".}
{.passL: "-Wl,--defsym=fwrite=0,--defsym=fflush=0,--defsym=strlen=0".}
{.passL: "-Wl,--defsym=calloc=0,--defsym=realloc=0,--defsym=free=0".}
{.passC: "-ffunction-sections -fdata-sections -fno-tree-loop-distribute-patterns".}
{.passC: "-fno-asynchronous-unwind-tables -fno-stack-protector".}

const
  SysRead = clong(0)
  SysWrite = clong(1)
  SysMmap = clong(9)
  SysMunmap = clong(11)
  SysReadv = clong(19)
  SysWritev = clong(20)
  SysArchPrctl = clong(158)
  SysExitGroup = clong(231)
  ArchSetFs = 0x1002
  EINTR = 4

type IOVec* = object
  base*, len*: int

proc syscall(n: clong): clong {.importc, header: "<unistd.h>", varargs.}

# Por convenção a TLS termina no endereço de FS, cuja primeira palavra aponta
# para si mesma. errno, o único dado usado, fica pouco abaixo dele.
var tls {.align: 64.}: array[1024, uint8]

proc errnoIsIntr(): bool =
  var e {.importc: "errno", header: "<errno.h>", nodecl.}: cint
  e == EINTR

proc halt*(code: int) {.noreturn.} =
  while true: discard syscall(SysExitGroup, code)

proc die*() {.noinline, noreturn.} = halt(1)

proc transfer(nr: clong; fd: int; a, n: int): int =
  ## Repete enquanto interrompida; qualquer outro erro encerra.
  while true:
    result = int(syscall(nr, fd, a, n))
    if result >= 0: return
    if not errnoIsIntr(): die()

proc sysRead*(a, n: int): int = transfer(SysRead, 0, a, n)
proc sysWrite*(a, n: int): int = transfer(SysWrite, 1, a, n)
proc sysReadv*(iov: ptr IOVec, n: int): int = transfer(SysReadv, 0, cast[int](iov), n)
proc sysWritev*(iov: ptr IOVec, n: int): int = transfer(SysWritev, 1, cast[int](iov), n)

proc mapPages*(n: int): int =
  # PROT_READ|PROT_WRITE, MAP_PRIVATE|MAP_ANONYMOUS
  result = int(syscall(SysMmap, 0, n, 3, 0x22, -1, 0))
  if result == -1: die()

proc unmapPages*(a, n: int) = discard syscall(SysMunmap, a, n)

proc fillBytes(d: pointer; c: cint; n: csize_t): pointer {.exportc: "memset".} =
  let p = cast[ptr UncheckedArray[uint8]](d)
  for i in 0 ..< int(n): p[i] = uint8(c and 255)
  d

proc copyBytes(d, s: pointer; n: csize_t): pointer {.exportc: "memcpy".} =
  let p = cast[ptr UncheckedArray[uint8]](d)
  let q = cast[ptr UncheckedArray[uint8]](s)
  for i in 0 ..< int(n): p[i] = q[i]
  d

proc camera() {.importc, cdecl.}       # definida em main.nim

proc entry() {.exportc: "_start", noreturn,
    codegenDecl: "__attribute__((force_align_arg_pointer, noreturn, used)) $# $#$#".} =
  let fs = cast[int](addr tls) + 960
  cast[ptr int](fs)[] = fs
  if syscall(SysArchPrctl, ArchSetFs, fs) != 0: die()
  camera()
  halt(0)
