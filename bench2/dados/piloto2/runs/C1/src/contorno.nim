## Operação 3. Borda replicada.
##
## Com Q(x,y) = soma do bloco 2x2 de canto superior esquerdo (x,y),
##   Gx+Gy = 2*(Q(x,y) - Q(x-1,y-1))   e   Gx-Gy = 2*(Q(x,y-1) - Q(x-1,y)),
## e |Gx|+|Gy| = max(|Gx+Gy|, |Gx-Gy|). Pares e ímpares ficam separados.
import simd, bufio

const Vet = 2048 + 128
template vetor(i: int): int = rascunho + 64 + i * Vet

type Estado = object
  t0, tf1, tf2: int         # T(-1), T(w-1), T(w-2) da última linha lida
  qf1, qf2: int             # Q(w-1), Q(w-2) da última linha de blocos

var ordem {.align(32).}: array[32, uint8]

template modulo(a, b: V): V = max16(abs16(a), abs16(b))
template juntar(e, o, ord: V): V =
  let z = packus16(e, o)
  shuf8(adds8(z, z), ord)

proc corrigirFim(e: var Estado, p, dst, w: int) {.inline.} =
  ## Última coluna: a replicação à direita não existe no fluxo de entrada.
  let u = px(p + w - 1)
  let t1 = 2 * u
  let t2 = if w > 1: u + px(p + w - 2) else: t1
  let q1 = e.tf1 + t1
  let q2 = e.tf2 + t2
  let g = max(abs(q1 - e.qf2), abs(e.qf1 - q2))
  u8(dst + w - 1) = uint8(min(255, 2 * g))
  e.tf1 = t1
  e.tf2 = t2
  e.qf1 = q1
  e.qf2 = q2

proc linhas[Dupla: static bool](
    e: var Estado, c, d, dst, w, qa, qn: int) =
  ## Emite a saída da linha anterior a c (e a de c, se Dupla).
  ## qa: Q anterior; qn: Q resultante; ambos com pares e depois ímpares.
  let
    uns = set8(1)
    ord = load(cast[int](addr ordem[0]))
    t = vetor(0)
    qm = vetor(6)           # ímpares do Q intermediário
  let c0 = 2 * px(c)
  when Dupla:
    let d0 = 2 * px(d)
    u16(qm - 2) = uint16(e.t0 + c0)
    u16(qn + Vet - 2) = uint16(c0 + d0)
    e.t0 = d0
  else:
    u16(qn + Vet - 2) = uint16(e.t0 + c0)
    e.t0 = c0
  template corpo(x: int) =
    let ce = maddubs(load(c + x), uns)
    let co = maddubs(load(c + x + 1), uns)
    let qe = add16(ce, load(t + x))
    let qo = add16(co, load(t + Vet + x))
    let pe = load(qa + x)
    let po = load(qa + Vet + x)
    when Dupla:
      store(qm + x, qo)
      let qoA = load(qm + x - 2)
    else:
      store(qn + x, qe)
      store(qn + Vet + x, qo)
      let qoA = load(qn + Vet + x - 2)
    let re = modulo(sub16(qe, load(qa + Vet + x - 2)), sub16(pe, qoA))
    let ro = modulo(sub16(qo, pe), sub16(po, qe))
    store(dst + x, juntar(re, ro, ord))
    when Dupla:
      let de = maddubs(load(d + x), uns)
      let dd = maddubs(load(d + x + 1), uns)
      store(t + x, de)
      store(t + Vet + x, dd)
      let ue = add16(ce, de)
      let uo = add16(co, dd)
      store(qn + x, ue)
      store(qn + Vet + x, uo)
      let se = modulo(sub16(ue, qoA), sub16(qe, load(qn + Vet + x - 2)))
      let so = modulo(sub16(uo, qe), sub16(qo, ue))
      store(dst + w + x, juntar(se, so, ord))
    else:
      store(t + x, ce)
      store(t + Vet + x, co)
  var x = 0
  let ult = (w - 1) and not 31
  while x < ult:
    corpo(x)
    x += 32
  when Dupla:
    if x > 0:               # o último vetor invade o início da linha seguinte
      let ini = load(dst + w)
      corpo(x)
      store(dst + w, ini)
    else:
      corpo(x)
    corrigirFim(e, c, dst, w)
    corrigirFim(e, d, dst + w, w)
  else:
    corpo(x)
    corrigirFim(e, c, dst, w)

proc contornar*(w, h: int) =
  for i in 0 ..< 32: ordem[i] = uint8(((i and 1) shl 3) or ((i and 15) shr 1))
  var p = consumir(w)
  var e {.noinit.}: Estado
  let u = px(p + w - 1)
  e.t0 = 2 * px(p)
  e.tf1 = 2 * u
  e.tf2 = if w > 1: u + px(p + w - 2) else: 2 * u
  e.qf1 = 2 * e.tf1
  e.qf2 = 2 * e.tf2
  var qa = vetor(2)
  var qn = vetor(4)
  u16(qa + Vet - 2) = uint16(2 * e.t0)
  let uns = set8(1)
  var x = 0
  while x < w:
    unroll(k, 2):
      let v = maddubs(load(p + x + k), uns)
      store(vetor(k) + x, v)
      store(qa + Vet*k + x, add16(v, v))
    x += 32
  var resta = h - 1         # linhas ainda não lidas
  while resta >= 2:
    p = consumir(2 * w)
    linhas[true](e, p, p + w, reservar(2 * w), w, qa, qn)
    p += w
    swap(qa, qn)
    resta -= 2
  if resta == 1:
    p = consumir(w)
    linhas[true](e, p, p, reservar(2 * w), w, qa, qn)
  else:
    linhas[false](e, p, p, reservar(w), w, qa, qn)
