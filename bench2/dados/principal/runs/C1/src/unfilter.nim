## Operação 1: reconstrução dos filtros por linha.
##
## Filtros 0, 1 e 2 são resolvidos linha a linha. Os filtros 3 e 4 dependem do pixel
## anterior já reconstruído, por isso até 32 dessas linhas ("pesadas") andam juntas em
## diagonal: a faixa i do vetor trata a coluna t-i, de modo que o vizinho superior da faixa
## i é o resultado da faixa i-1 no passo anterior. Uma linha entre duas pesadas não impede
## o lote: linhas 0/1 já estão prontas e linhas 2 viram um deslocamento somado a B.
import simd, ioutil

const
  Slots = 160                # linhas no anel
  Group = 32                 # linhas por leitura
  Left = 32                  # margem zerada à esquerda (inclui o byte de filtro)
  Right = 64                 # margem que recebe lixo de gravações largas

type
  Above = enum abDone, abHeavy, abPartial   # estado da linha imediatamente superior
  Wave = object
    count: int
    paeth, avg, offsets: bool
    rowOff, upOff: array[32, int32]
    isPaeth, chained: array[32, uint8]
    partials: int                           # linhas do filtro 2 à espera da origem
    line, origin: array[Slots, Bytes]

proc subRow(p: Bytes, w: int) =
  ## Soma de prefixos módulo 256.
  let
    rep {.global.} = [15'u8, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15]
    last = bcast128(load128(unsafeAddr rep))
    z = zero()
  var acc = zero()
  var x = 0
  while x < w:
    template one(o: static int) =
      block:
        var v = load(p +! (x + o))
        v = add8(v, slliBytes(v, 1))
        v = add8(v, slliBytes(v, 2))
        v = add8(v, slliBytes(v, 4))
        v = add8(v, slliBytes(v, 8))
        v = add8(v, perm128(z, shuf8(v, last), 0x20))
        v = add8(v, acc)
        store(p +! (x + o), v)
        acc = set8((p +! (x + o))[31])
    one(0)
    one(32)
    x += 64

proc addRow(p, up: Bytes, w: int) =
  var x = 0
  while x < w:
    store(p +! x, add8(load(p +! x), load(up +! x)))
    store(p +! (x + 32), add8(load(p +! (x + 32)), load(up +! (x + 32))))
    x += 64

proc scalarRow(p, up: Bytes, w: int, isPaeth: bool) =
  if isPaeth:
    var a, c = 0
    for x in 0 ..< w:
      let
        b = int(up[x])
        pa = abs(b - c)
        pb = abs(a - c)
        pc = abs(a + b - 2 * c)
        q = if pa <= pb and pa <= pc: a elif pb <= pc: b else: c
      a = (q + int(p[x])) and 255
      p[x] = uint8(a)
      c = b
  else:
    var a = 0
    for x in 0 ..< w:
      a = (((a + int(up[x])) shr 1) + int(p[x])) and 255
      p[x] = uint8(a)

template paeth(a, b, c: M256i): M256i =
  ## Com lo = min(a,b), hi = max(a,b), u = c-lo e v = hi-c (saturados em zero):
  ## hi vence se v >= 2u, lo vence se u >= 2v e c nos demais casos.
  block:
    let
      lo = min8(a, b)
      hi = max8(a, b)
      u = subs8(c, lo)
      v = subs8(hi, c)
      du = subs8(v, u)
      dv = subs8(u, v)
    blendv8(blendv8(c, hi, cmpeq8(max8(du, u), du)), lo, cmpeq8(max8(dv, v), dv))

proc wave(hasPaeth, hasAvg, hasOffsets: static bool, base: Bytes, wv: Wave, w: int) =
  let
    ri = gatherIndex(wv.rowOff)
    shuf = transposeIdx()
    one = set8(1)
  # Com o filtro 3 presente trabalha-se com os complementos de a, b e c: a média com piso
  # vira a média com teto, que é uma só instrução, e Paeth é invariante a essa troca.
  const neg = hasOffsets and hasAvg
  let ones = set8(255)
  when hasOffsets:
    let ui = gatherIndex(wv.upOff)
    let chained = (when neg: load(unsafeAddr wv.chained) xor ones
                   else: load(unsafeAddr wv.chained))
  when hasPaeth and hasAvg:
    let isPaeth = load(unsafeAddr wv.isPaeth)
  let top = base +! int(wv.upOff[0])
  var
    a = (when neg: ones else: zero())
    c = a
    t = 0
  while t < w + 31:
    var s {.noinit.}: array[16, M256i]
    template quad(q: static int) =
      block:
        let bt = base +! (t + q)
        var r0 {.noinit.}, r1 {.noinit.}, r2 {.noinit.}, r3 {.noinit.}: M256i
        var u0 {.noinit.}, u1 {.noinit.}, u2 {.noinit.}, u3 {.noinit.}: M256i
        gather4Cols(bt, ri, shuf, r0, r1, r2, r3)
        when hasOffsets:
          gather4Cols(bt, ui, shuf, u0, u1, u2, u3)
        template step(k: static int, res, up: M256i) =
          block:
            when hasOffsets:
              let prev = alignr8(a, perm128(a, a, 0x08), 15)
              let b = (when neg: sub8(prev or chained, up) else: add8(prev and chained, up))
            else:
              # O byte 15 da metade baixa carregada é o pixel acima da faixa 0.
              let b = alignr8(a, perm128(a, load(top +! (t + q + k - 15)), 0x02), 15)
            template mean(): M256i =
              when neg: avg8(a, b)
              else: sub8(avg8(a, b), (a xor b) and one)
            let pred = (when hasPaeth and hasAvg: blendv8(mean(), paeth(a, b, c), isPaeth)
                        elif hasPaeth: paeth(a, b, c)
                        else: mean())
            a = (when neg: sub8(pred, res) else: add8(pred, res))
            s[q + k] = (when neg: a xor ones else: a)
            c = b
        step(0, r0, u0)
        step(1, r1, u1)
        step(2, r2, u2)
        step(3, r3, u3)
    quad(0)
    quad(4)
    quad(8)
    quad(12)
    template put(k: static int, v: M256i) =
      store128(base +! (t + int(wv.rowOff[k])), low128(v))
      store128(base +! (t + int(wv.rowOff[k + 16])), extract128(v, 1))
    transpose16x32(s, put)
    t += 16

proc reset(wv: var Wave) =
  wv.count = 0
  wv.partials = 0
  wv.paeth = false
  wv.avg = false
  wv.offsets = false

proc complete(wv: var Wave, mem, zeroRow, trash: Bytes, w: int) =
  ## Reconstrói as linhas pesadas do lote e as linhas do filtro 2 que dependem delas.
  let
    n = wv.count
    offZero = int32(cast[int](zeroRow) - cast[int](mem))
    offTrash = int32(cast[int](trash) - cast[int](mem))
  # Cada linha parcial do filtro 2 soma-se à pesada de origem só no fim.
  if n <= 3:
    for i in 0 ..< n:
      let p = mem +! (int(wv.rowOff[i]) + i)
      var src = mem +! (int(wv.upOff[i]) + i)
      if wv.chained[i] != 0:
        let origin = mem +! (int(wv.rowOff[i - 1]) + i - 1)
        if src == zeroRow: src = origin
        else:
          # Vizinha = parcial + origem; materializada em trash.
          var x = 0
          while x < w:
            store(trash +! x, add8(load(src +! x), load(origin +! x)))
            x += 32
          src = trash
      scalarRow(p, src, w, wv.isPaeth[i] != 0)
  else:
    for i in n ..< 32:
      wv.rowOff[i] = offTrash - int32(i)
      wv.upOff[i] = offZero - int32(i)
      wv.isPaeth[i] = 0
      wv.chained[i] = 0
    if wv.offsets:
      if wv.paeth and wv.avg: wave(true, true, true, mem, wv, w)
      elif wv.paeth: wave(true, false, true, mem, wv, w)
      else: wave(false, true, true, mem, wv, w)
    else:
      if wv.paeth and wv.avg: wave(true, true, false, mem, wv, w)
      elif wv.paeth: wave(true, false, false, mem, wv, w)
      else: wave(false, true, false, mem, wv, w)
  for i in 0 ..< wv.partials: addRow(wv.line[i], wv.origin[i], w)
  wv.reset()

proc unfilterFrame*(w, h: int) =
  let
    stride = roundUp(Left + w + Right, 32)
    slots = min(Slots, roundUp(h, Group) + Group)
    mem = arena((slots + 2) * stride + Left)
    zeroRow = mem +! (slots * stride + Left)       # só zeros
    trash = zeroRow +! stride                      # saída das faixas ociosas
    offZero = int32(slots * stride + Left)
  template row(y: int): Bytes = mem +! ((y mod slots) * stride + Left)
  fill(zeroRow +! -Left, stride, zero())
  fill(trash +! -Left, stride, zero())
  var
    wv {.noinit.}: Wave
    readCnt, written, settled = 0        # linhas lidas, escritas e já reconstruídas
    up = zeroRow
    above = abDone
  wv.reset()

  template emit(limit: int) =
    while written < limit:
      let first = written mod slots
      let m = min(limit - written, slots - first)
      writeRows(row(written), stride, w, m)
      written += m

  template flush(upTo: int) =
    ## Conclui todas as linhas anteriores a upTo.
    if wv.count > 0: complete(wv, mem, zeroRow, trash, w)
    above = abDone
    settled = upTo

  for y in 0 ..< h:
    if y == readCnt:
      let n = min(Group, h - readCnt)
      # A linha anterior à primeira pendente ainda serve de vizinha superior.
      if readCnt + n - settled + 1 > slots: flush(y)
      if readCnt + n - written + 1 > slots: emit(settled)
      readRows(row(readCnt) +! -1, stride, w + 1, n)
      readCnt += n
    let line = row(y)
    let kind = (line +! -1)[0]
    store(line +! -Left, zero())
    case kind
    of 0: above = abDone
    of 1:
      subRow(line, w)
      above = abDone
    of 2:
      if above == abDone: addRow(line, up, w)
      else:
        if above == abPartial: addRow(line, up, w)
        above = abPartial
        let i = wv.count - 1
        wv.line[wv.partials] = line
        wv.origin[wv.partials] = mem +! (int(wv.rowOff[i]) + i)
        inc wv.partials
    of 3, 4:
      let i = wv.count
      wv.rowOff[i] = int32((y mod slots) * stride + Left - i)
      wv.chained[i] = (if above == abDone: 0'u8 else: 255'u8)
      if above == abHeavy: wv.upOff[i] = offZero - int32(i)
      else:
        wv.upOff[i] = int32(cast[int](up) - cast[int](mem) - i)
        if i > 0: wv.offsets = true
      if kind == 4:
        wv.isPaeth[i] = 255
        wv.paeth = true
      else:
        wv.isPaeth[i] = 0
        wv.avg = true
      above = abHeavy
      inc wv.count
      if wv.count == 32: flush(y + 1)
    else: fail()
    up = line
  flush(h)
  emit(h)
