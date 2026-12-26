## E/S direta por chamadas de sistema e uma única arena mapeada por quadro.
##
## Tudo passa pela função `syscall` da libc, a única que o programa usa: assim o
## executável dispensa a inicialização da libc (ver main.nim).

import simd

proc syscall(number: clong): clong {.importc, header: "<unistd.h>", varargs.}
var errno {.importc, header: "<errno.h>".}: cint

const
  # Números do Linux x86-64.
  SysRead = 0
  SysWrite = 1
  SysMmap = 9
  SysMunmap = 11
  SysReadv = 19
  SysWritev = 20
  SysArchPrctl = 158
  SysExitGroup = 231
  Eintr = 4
  maxIov = 128

type IOVec {.importc: "struct iovec", header: "<sys/uio.h>".} = object
  iov_base: pointer
  iov_len: csize_t

type Vector = object
  ## Lista de E/S vetorizada, reaproveitada enquanto os argumentos se repetem.
  v: array[maxIov, IOVec]
  base, stride, width, count: int

var inputs, outputs: Vector

var threadArea: array[1024, uint8]

proc setupThreadArea*() =
  ## `errno` é local à thread, isto é, relativo ao registrador FS, que o núcleo
  ## entrega zerado. Aponta-o para uma área estática com folga dos dois lados.
  const ArchSetFs = 0x1002
  discard syscall(SysArchPrctl, clong(ArchSetFs), addr threadArea[512])

proc exit*(code: int) {.noreturn, noinline.} =
  while true: discard syscall(SysExitGroup, clong(code))

proc fail*() {.noreturn, noinline.} = exit(1)

proc readUpTo*(p, n: int): int =
  ## Lê até n bytes, retornando menos somente no fim da entrada.
  while result < n:
    let k = syscall(SysRead, clong(0), p + result, n - result)
    if k > 0: result += k
    elif k == 0: return
    elif errno != Eintr: fail()

proc readExact*(p, n: int) =
  if readUpTo(p, n) != n: fail()

proc writeExact*(p, n: int) =
  var done = 0
  while done < n:
    let k = syscall(SysWrite, clong(1), p + done, n - done)
    if k > 0: done += k
    elif k == 0 or errno != Eintr: fail()

proc rowsIo(vec: var Vector, p, stride, w, n: int, output: static bool) =
  var row = 0
  while row < n:
    let
      cnt = min(maxIov, n - row)
      base = p + row*stride
    if vec.base != base or vec.stride != stride or vec.width != w or vec.count < cnt:
      for i in 0 ..< cnt:
        vec.v[i].iov_base = cast[pointer](base + i*stride)
        vec.v[i].iov_len = csize_t(w)
      vec.base = base
      vec.stride = stride
      vec.width = w
      vec.count = cnt
    row += cnt
    var
      i = 0
      left = cnt*w
    while left > 0:
      var k = when output: int(syscall(SysWritev, clong(1), addr vec.v[i], cnt - i))
              else: int(syscall(SysReadv, clong(0), addr vec.v[i], cnt - i))
      if k <= 0:
        if k < 0 and errno == Eintr: continue
        fail()
      left -= k
      if left == 0: break
      # Transferência parcial, normal em pipes: avança e invalida a lista.
      vec.base = 0
      while k >= int(vec.v[i].iov_len):
        k -= int(vec.v[i].iov_len)
        inc i
      vec.v[i].iov_base = cast[pointer](cast[int](vec.v[i].iov_base) + k)
      vec.v[i].iov_len = csize_t(int(vec.v[i].iov_len) - k)

proc readRows*(p, stride, w, n: int) =
  if n <= 0: return
  if stride == w: readExact(p, w * n)
  else: rowsIo(inputs, p, stride, w, n, false)

proc writeRows*(p, stride, w, n: int) =
  if n <= 0: return
  if stride == w: writeExact(p, w * n)
  else: rowsIo(outputs, p, stride, w, n, true)

var
  arenaBase, arenaSize: int

proc arena*(size: int): int =
  ## Devolve uma região com ao menos `size` bytes, alinhada a página. O
  ## conteúdo é indefinido. A região anterior é liberada antes de crescer.
  if size > arenaSize:
    if arenaSize > 0: discard syscall(SysMunmap, arenaBase, arenaSize)
    arenaSize = (size + 4095) and not 4095
    const
      ReadWrite = 3
      PrivateAnonymous = 0x22
    let p = int(syscall(SysMmap, clong(0), arenaSize, clong(ReadWrite),
                        clong(PrivateAnonymous), clong(-1), clong(0)))
    if p == -1: fail()
    arenaBase = p
  arenaBase

proc fill*(p, n: int, b: uint8) =
  ## Preenche exatamente n bytes.
  let v = set8(cast[cchar](b))
  var
    q = p
    e = p + n
  while q + 128 <= e:
    unroll4(k): store(q + 32*k, v)
    q += 128
  while q + 32 <= e:
    store(q, v)
    q += 32
  if q < e:
    if n >= 32: store(e - 32, v)
    else:
      while q < e:
        cast[ptr uint8](q)[] = b
        inc q

proc copyRow*(dst, src, w: int) =
  ## Copia w bytes arredondados para cima até múltiplo de 32.
  var x = 0
  while x + 128 <= w:
    unroll4(k): store(dst + x + 32*k, load(src + x + 32*k))
    x += 128
  while x < w:
    store(dst + x, load(src + x))
    x += 32
