## Operação 3: Sobel com borda replicada.
##
## Sejam S as somas dos blocos 2x2. Como Gx+Gy = 2(S11-S00) e
## Gx-Gy = 2(S01-S10), vale |Gx|+|Gy| = 2*max(|S11-S00|, |S01-S10|), exato.
## S11, S00, S01 e S10 são os blocos que tocam o pixel central pelos cantos.
import simd, bio
{.localPassC: "-mavx2".}

const planeBytes = 2 * (maxSide div 2 + 64)

# Planos de palavras contíguos, para um só registrador de índice endereçar todos.
type Plane = enum
  pairOdd, pairEven              ## p[2j-1]+p[2j] e p[2j]+p[2j+1] da linha anterior
  boxOdd0, boxOdd1, boxEven0, boxEven1  ## somas 2x2 correspondentes, 2 gerações

var
  planes: array[Plane, array[planeBytes div 2, uint16]]
  scratch: array[maxSide + 64, uint8]

let interleave = block:           ## devolve os planos à ordem dos pixels
  var a: array[32, uint8]
  for i in 0 ..< 32: a[i] = uint8((i mod 16) div 2 + (i mod 2) * 8)
  a

proc nextRow[gen: static int](p, dst: pointer, w: int) =
  ## Consome uma linha com p[-1] e p[w] replicados; emite a linha anterior.
  const
    newOdd = Plane(ord(boxOdd0) + gen)
    oldOdd = Plane(ord(boxOdd1) - gen)
    newEven = Plane(ord(boxEven0) + gen)
    oldEven = Plane(ord(boxEven1) - gen)
  let
    ones = set8(1)
    order = load(unsafeAddr interleave[0])
    first = 2 * uint16(cast[Bytes](p)[0])
    base = addr planes
  planes[newOdd][0] = first + planes[pairOdd][0]
  planes[pairOdd][0] = first
  eachVec(x, w):
    template cell(q: Plane, next = 0): pointer =
      at(base, x + ord(q) * planeBytes + 2 * next)
    let
      sY = madd8(load(at(p, x)), ones)
      sZ = madd8(load(at(p, x + 1)), ones)
      qY = add16(sY, load(cell(pairEven)))
      qZ = add16(sZ, load(cell(pairOdd, 1)))
      oY = load(cell(oldEven))
    store(cell(pairEven), sY)
    store(cell(pairOdd, 1), sZ)
    store(cell(newEven), qY)
    store(cell(newOdd, 1), qZ)
    let
      qX = load(cell(newOdd))    # depois do store: inclui qZ
      e = max16(abs16(sub16(qY, load(cell(oldOdd)))), abs16(sub16(qX, oY)))
      o = max16(abs16(sub16(qZ, oY)), abs16(sub16(qY, load(cell(oldOdd, 1)))))
      m = shuffle(packus16(e, o), order)
    store(at(dst, x), adds8(m, m))

proc contour*(w, h: int) =
  const start = 64
  let cap = min(h, (128 * 1024) div w)
  var gen, y = 0
  template feed(p, dst: pointer) =
    if gen == 0: nextRow[0](p, dst, w) else: nextRow[1](p, dst, w)
    gen = 1 - gen
  while y < h:
    let n = min(cap, h - y)
    readExact(addr arena[start], n * w)
    for i in 0 ..< n:
      # p[-1] pertence a uma linha já consumida; p[w] é da próxima: restaura
      let p = cast[Bytes](addr arena[start + i * w])
      cast[Bytes](at(p, -1))[0] = p[0]
      let saved = p[w]
      p[w] = p[w - 1]
      if y + i == 0:
        feed(p, addr scratch[0])   # linha -1
        feed(p, addr scratch[0])   # linha 0
      else:
        feed(p, reserve(w))
        commit(w)
      if y + i == h - 1:
        feed(p, reserve(w))        # linha h
        commit(w)
      p[w] = saved
    y += n
