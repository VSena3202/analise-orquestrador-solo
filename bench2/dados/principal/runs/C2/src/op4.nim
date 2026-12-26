## Operação 4: máximo menos mínimo na janela recortada.
##
## Vertical, quatro linhas por passada:
##  * r <= 4: união direta das linhas, compartilhando o miolo comum. Repetir a
##    linha da borda equivale a recortar, pois ela já pertence à janela;
##  * r >= 5: van Herk/Gil-Werman em blocos de L = 2r+1 linhas (prefixo corrente
##    contra sufixo do bloco anterior), com custo independente de r.
## Horizontal: janelas quadruplicadas ou dobradas no lugar e união final de poucos
## termos. Fora da imagem vale a identidade (0 no máximo, 255 no mínimo).
import simd, rowio

{.localPassC: "-fno-ivopts -fno-tree-slsr".}          # ver nota em op2

const
  Ahead = 8                # linhas lidas por vez
  Group = 4                # linhas por passada vertical
  Left = 96
  Line = Left + 2048 + 192
  LoOff = Group * Line     # dos máximos aos mínimos verticais
  AccOff = 2048 + 64
  OutStride = 2048 + 32

template op(isMax: static bool; a, b: V): V =
  when isMax: max8(a, b) else: min8(a, b)

proc direct[rad: static int](rows: ptr array[12, int]; v0, W: int) {.noinline.} =
  ## Janelas verticais das linhas y..y+3; rows[i] é a linha y-rad+i, já limitada.
  var v = v0
  var x = 0
  let
    a0 = rows[0]
    a1 = rows[1]
    a2 = rows[2]
    a3 = rows[3]
    a4 = rows[4]
    a5 = rows[5]
    a6 = rows[6]
    a7 = rows[7]
    a8 = rows[8]
    a9 = rows[9]
    aa = rows[10]
    ab = rows[11]
  template a(i: int): V =
    ld((when i == 0: a0 elif i == 1: a1 elif i == 2: a2 elif i == 3: a3
        elif i == 4: a4 elif i == 5: a5 elif i == 6: a6 elif i == 7: a7
        elif i == 8: a8 elif i == 9: a9 elif i == 10: aa else: ab) + x)
  template plane(m: static bool; o: int) =
    block:
      when rad == 1:
        let c = op(m, a(2), a(1))
        let d = op(m, a(3), a(4))
        st(v + o, op(m, c, a(0)))
        st(v + o + Line, op(m, c, a(3)))
        st(v + o + 2 * Line, op(m, d, a(2)))
        st(v + o + 3 * Line, op(m, d, a(5)))
      else:
        var c = op(m, a(3), a(4))      # linhas comuns às quatro janelas
        when rad >= 3: c = op(m, op(m, c, a(5)), a(6))
        when rad >= 4: c = op(m, op(m, c, a(7)), a(8))
        const n = 2 * rad + 1
        let t2 = op(m, c, a(2))
        let b1 = op(m, c, a(n))
        let u = op(m, a(n + 1), b1)
        let t = op(m, a(1), t2)
        st(v + o, op(m, t, a(0)))
        st(v + o + Line, op(m, t, a(n)))
        st(v + o + 2 * Line, op(m, u, a(2)))
        st(v + o + 3 * Line, op(m, u, a(n + 2)))
  while x < W:
    plane(true, 0)
    plane(false, LoOff)
    v += 32
    x += 32

proc prefix[n: static int; hasNew, hasSuf, hasOut: static bool](
    p0, step, hi0, lo0, sufStep, acc0, v0, W: int) {.noinline.} =
  ## acc = op(acc, linha nova); saída = op(acc, sufixo).
  var
    p = p0
    sh = hi0
    sl = lo0
    acc = acc0
    v = v0
  let
    p3 = 3 * step
    s3 = 3 * sufStep
    e = v0 + W
  while v < e:
    var a = ld(acc)
    var b = ld(acc + AccOff)
    template row(j, po, so: int) =
      when hasNew:
        a = max8(a, ld(p + po))
        b = min8(b, ld(p + po))
      when hasOut:
        when hasSuf:
          st(v + j * Line, max8(a, ld(sh + so)))
          st(v + j * Line + LoOff, min8(b, ld(sl + so)))
        else:
          st(v + j * Line, a)
          st(v + j * Line + LoOff, b)
    row(0, 0, 0)
    when n > 1: row(1, step, sufStep)
    when n > 2: row(2, 2 * step, 2 * sufStep)
    when n > 3: row(3, p3, s3)
    when hasNew:
      st(acc, a)
      st(acc + AccOff, b)
      p += 32
    when hasSuf:
      sh += 32
      sl += 32
    acc += 32
    v += 32

proc suffix[n: static int](p0, lo0, step, fromHi, fromLo, W: int) {.noinline.} =
  ## Linhas p0 .. p0+(n-1)·step, de baixo para cima, continuando da linha from.
  var
    p = p0
    lo = lo0
    fh = fromHi
    fl = fromLo
  let
    s3 = 3 * step
    e = p0 + W
  while p < e:
    var a = ld(fh)
    var b = ld(fl)
    template row(o: int) =
      a = max8(a, ld(p + o))
      b = min8(b, ld(p + o))
      st(p + o, a)
      st(lo + o, b)
    when n > 3: row(s3)
    when n > 2: row(2 * step)
    when n > 1: row(step)
    row(0)
    p += 32
    lo += 32
    fh += 32
    fl += 32

# Os dois planos têm ponteiros próprios: com um só, o GCC materializa cada
# endereço compartilhado em uma instrução à parte.
proc widen[k: static int](v0, r, w, W: int) {.noinline.} =
  ## Janela w -> k·w ancorada à esquerda, no lugar, nos dois planos.
  var hi = v0 - r
  var lo = hi + LoOff
  let e = v0 + W + r
  let w3 = 3 * w
  while hi < e:
    template plane(m: static bool; v: int) =
      when k == 4:
        st(v, op(m, op(m, op(m, ld(v), ld(v + w)), ld(v + 2 * w)), ld(v + w3)))
      else: st(v, op(m, ld(v), ld(v + w)))
    plane(true, hi)
    plane(false, lo)
    hi += 32
    lo += 32

proc finish[m: static int](v0, dst, r, w, W: int) {.noinline.} =
  ## União de m janelas de largura w cobrindo [x-r, x+r]; grava a amplitude.
  var hi = v0 - r
  var lo = hi + LoOff
  var d = dst
  let
    last = 2 * r + 1 - w
    w3 = 3 * w
    w5 = 5 * w
    e = dst + W
  while d < e:
    template cover(isMax: static bool; v: int): V =
      var t = ld(v)
      when m >= 2: t = op(isMax, t, ld(v + last))
      when m >= 3: t = op(isMax, t, ld(v + w))
      when m >= 4: t = op(isMax, t, ld(v + 2 * w))
      when m >= 5: t = op(isMax, t, ld(v + w3))
      when m >= 6: t = op(isMax, t, ld(v + 4 * w))
      when m >= 7: t = op(isMax, t, ld(v + w5))
      t
    let a = cover(true, hi)
    let b = cover(false, lo)
    st(d, sub8(a, b))
    hi += 32
    lo += 32
    d += 32

proc horizontal(v, dst, r, W: int) =
  ## Janela horizontal de uma linha; v aponta para os máximos verticais.
  let zero = zeroV()
  let full = set8(255)
  st(v - 32, zero)
  st(v - 64, zero)
  st(v + W, zero)
  st(v + W + 32, zero)
  st(v + W + 64, zero)
  st(v + LoOff - 32, full)
  st(v + LoOff - 64, full)
  st(v + LoOff + W, full)
  st(v + LoOff + W + 32, full)
  st(v + LoOff + W + 64, full)
  let L = 2 * r + 1
  var w = 1
  while L > 8 * w:
    widen[4](v, r, w, W)
    w *= 4
  if w > 1 and L > 6 * w:
    widen[2](v, r, w, W)
    w *= 2
  case (L + w - 1) div w
  of 1: finish[1](v, dst, r, w, W)
  of 2: finish[2](v, dst, r, w, W)
  of 3: finish[3](v, dst, r, w, W)
  of 4: finish[4](v, dst, r, w, W)
  of 5: finish[5](v, dst, r, w, W)
  of 6: finish[6](v, dst, r, w, W)
  else: finish[7](v, dst, r, w, W)

template perCount(n: int; call: untyped) =
  case n
  of 1: call(1)
  of 2: call(2)
  of 3: call(3)
  else: call(4)

proc localRange*(W, H, r: int) =
  let L = 2 * r + 1
  let stride = W + 32
  let small = r <= 4
  let ringRows = if small: 24 else: L + Ahead
  let ring = buffer((ringRows + (if small: 0 else: L)) * stride + 64)
  let v = scratch() + Left
  let acc = scratch() + 2 * LoOff
  let dst = acc + 2 * AccOff
  var pending = 0
  var have = 0                         # linhas reais já lidas
  template slot(i: int): int = ring + (i mod ringRows) * stride

  template more() =
    var m = min(Ahead, H - have)
    while m > 0:
      let k = have mod ringRows
      let c = min(m, ringRows - k)
      readRows(ring + k * stride, stride, W, c)
      have += c
      m -= c

  template deliver(n: int) =
    for j in 0 ..< n:
      horizontal(v + j * Line, dst + pending * OutStride, r, W)
      inc pending
      if pending == Ahead:
        writeRows(dst, OutStride, W, pending)
        pending = 0

  if small:
    var rows {.noinit.}: array[12, int]
    for y in countup(0, H - 1, Group):
      while have < min(H, y + Group + r): more()
      for i in 0 .. 2 * r + 3: rows[i] = slot(min(max(y - r + i, 0), H - 1))
      for i in 2 * r + 4 .. 11: rows[i] = ring
      case r
      of 0: 
        for j in 0 ..< Group:
          for x in countup(0, W - 1, 32):
            st(v + j * Line + x, zeroV())
            st(v + j * Line + LoOff + x, zeroV())
      of 1: direct[1](addr rows, v, W)
      of 2: direct[2](addr rows, v, W)
      of 3: direct[3](addr rows, v, W)
      else: direct[4](addr rows, v, W)
      deliver(min(Group, H - y))
  else:
    # Índice virtual z = linha + r; linhas reais ocupam z em [r, zEnd).
    # O sufixo de máximo sobrescreve o anel; o de mínimo tem plano próprio.
    let loPlane = ring + ringRows * stride
    let zEnd = H + r
    template hiSlot(z: int): int = slot(z)
    template loSlot(z: int): int = loPlane + (z mod L) * stride
    var start = 0
    have = 0
    while start - 2 * r < H:
      fill(acc, W, zeroV())
      fill(acc + AccOff, W, set8(255))
      let stop = start + L
      var z = max(start, r)
      while z < stop:
        let y = z - 2 * r
        if y >= H: break
        let real = z < zEnd
        if real and z - r == have:
          # O anel é indexado por z: lê a partir da fenda correspondente.
          var m = min(Ahead, H - have)
          while m > 0:
            let k = (have + r) mod ringRows
            let c = min(m, ringRows - k)
            readRows(ring + k * stride, stride, W, c)
            have += c
            m -= c
        if z == stop - 1:
          # Janela igual ao bloco inteiro.
          if real: prefix[1, true, false, true](hiSlot(z), 0, 0, 0, 0, acc, v, W)
          else: prefix[1, false, false, true](0, 0, 0, 0, 0, acc, v, W)
          deliver(1)
          break
        var n = min(Group, stop - 1 - z)
        if real: n = min(n, min(have + r - z, ringRows - z mod ringRows))
        if y < 0:
          # Só há o que acumular se a linha existir.
          if real:
            template call(k: int) =
              prefix[k, true, false, false](hiSlot(z), stride, 0, 0, 0, acc, v, W)
            perCount(n, call)
        else:
          n = min(n, H - y)
          # Antes de r só há linhas virtuais: todas usam o sufixo de r.
          let s = max(y, r)
          let step = if y < r: 0 else: stride
          n = min(n, if y < r: r - y else: ringRows - y mod ringRows)
          if real:
            template call(k: int) =
              prefix[k, true, true, true](hiSlot(z), stride, hiSlot(s), loSlot(s), step, acc, v, W)
            perCount(n, call)
          else:
            template call(k: int) =
              prefix[k, false, true, true](0, 0, hiSlot(s), loSlot(s), step, acc, v, W)
            perCount(n, call)
          deliver(n)
        z += n
      var j = min(stop, zEnd) - 1
      let first = max(start, r)
      if j >= first and stop - 2 * r < H:
        for x in countup(0, W - 1, 32): st(loSlot(j) + x, ld(hiSlot(j) + x))
        dec j
        while j >= first:
          let n = min(min(Group, j - first + 1), j mod ringRows + 1)
          let p = hiSlot(j) - (n - 1) * stride
          let q = loSlot(j) - (n - 1) * stride
          template call(k: int) =
            suffix[k](p, q, stride, hiSlot(j + 1), loSlot(j + 1), W)
          perCount(n, call)
          j -= n
      start = stop
  if pending > 0: writeRows(dst, OutStride, W, pending)
