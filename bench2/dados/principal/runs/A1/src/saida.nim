## Acumulador de linhas prontas, contíguas, com folga para gravações vetoriais.
import simd, sysio

{.push raises: [].}

type Saida* = object
  buf: P
  used, cap: int

const Alvo = 16384

proc saidaBytes*(w: int): int = max(Alvo, w) + 64

proc init*(s: var Saida, buf: P, w: int) =
  s.buf = buf
  s.used = 0
  s.cap = max(Alvo, w)

proc flush*(s: var Saida) =
  if s.used > 0:
    writeFull(s.buf, s.used)
    s.used = 0

proc row*(s: var Saida, w: int): P {.inline.} =
  ## Próxima linha; as linhas devem ser preenchidas em ordem.
  if s.used + w > s.cap: s.flush()
  result = s.buf +! s.used
  s.used += w

proc copia*(w, h: int) =
  ## Repassa w*h bytes sem alteração.
  let n = 65536
  let b = allocZ(n)
  var left = w * h
  while left > 0:
    let k = min(n, left)
    if not readFull(b, k): fail()
    writeFull(b, k)
    left -= k
  release(b, n)

proc zeros*(w, h: int) =
  ## Consome w*h bytes e emite a mesma quantidade de zeros.
  let n = 65536
  let b = allocZ(2 * n)
  var left = w * h
  while left > 0:
    let k = min(n, left)
    if not readFull(b, k): fail()
    writeFull(b +! n, k)
    left -= k
  release(b, 2 * n)
