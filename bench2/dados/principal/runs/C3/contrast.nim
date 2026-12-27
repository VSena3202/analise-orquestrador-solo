## Operação 4: máximo e mínimo em janela recortada.
## Horizontal: janelas crescentes combinadas por sobreposição (replicar a borda
## não altera extremos de uma janela recortada, que sempre contém a borda).
## Vertical: blocos de van Herk; o anel guarda sufixos do bloco anterior e
## linhas do bloco corrente nas mesmas posições.
import simd, cameraio, vecutil

# Só os procedimentos marcados usam AVX2; main.nim confere a CPU antes.
{.pragma: avx2, raises: [], codegenDecl: "__attribute__((target(\"avx2\"), noinline)) $# $#$#".}

type Step = tuple[arity, size, reach: int]
  ## Une `arity` janelas de tamanho `size` em uma de tamanho `reach`.

proc plan(width: int): seq[Step] =
  var cur = 1
  while cur < width:
    let f = (width + cur - 1) div cur
    let k = if f <= 3: f elif f in 5 .. 6 or f == 9: 3 else: 4
    let reach = min(cur * k, width)
    result.add (k, cur, reach)
    cur = reach

template widenBody(k: static int) {.dirty.} =
  let o1 = size
  let o2 = if k == 4: 2 * size else: reach - size
  let o3 = reach - size
  vloop(x, n):
    var hi = ld(srcHi, x)
    var lo = if same: hi else: ld(srcLo, x)
    when k == 2:
      hi = maxb(hi, ld(srcHi, x + o3))
      lo = minb(lo, ld(srcLo, x + o3))
    else:
      hi = maxb(maxb(hi, ld(srcHi, x + o1)), ld(srcHi, x + o2))
      lo = minb(minb(lo, ld(srcLo, x + o1)), ld(srcLo, x + o2))
      when k == 4:
        hi = maxb(hi, ld(srcHi, x + o3))
        lo = minb(lo, ld(srcLo, x + o3))
    st(dstHi, x, hi)
    st(dstLo, x, lo)

template widenProc(name: untyped, k: static int, eq: static bool) {.dirty.} =
  proc name(srcHi, srcLo, dstHi, dstLo: Bytes, size, reach, n: int) {.avx2.} =
    const same = eq
    widenBody(k)

widenProc(first2, 2, true)
widenProc(first3, 3, true)
widenProc(first4, 4, true)
widenProc(next2, 2, false)
widenProc(next3, 3, false)
widenProc(next4, 4, false)

proc combine(preHiIn, preLoIn, preHi, preLo, newHi, newLo, sufHi, sufLo, dst: Bytes,
             w: int) {.avx2.} =
  vloop(x, w):
    let hi = maxb(ld(preHiIn, x), ld(newHi, x))
    let lo = minb(ld(preLoIn, x), ld(newLo, x))
    st(preHi, x, hi)
    st(preLo, x, lo)
    st(dst, x, subb(maxb(hi, ld(sufHi, x)), minb(lo, ld(sufLo, x))))

proc suffixes(hi, lo: Bytes, stride, rows: int) {.avx2.} =
  ## Acumula de baixo para cima, por faixas de dois vetores.
  var x = 0
  while x < stride:
    var o = x + (rows - 1) * stride
    var h0 = ld(hi, o)
    var h1 = ld(hi, o + 32)
    var l0 = ld(lo, o)
    var l1 = ld(lo, o + 32)
    while o > x:
      o -= stride
      h0 = maxb(h0, ld(hi, o)); st(hi, o, h0)
      h1 = maxb(h1, ld(hi, o + 32)); st(hi, o + 32, h1)
      l0 = minb(l0, ld(lo, o)); st(lo, o, l0)
      l1 = minb(l1, ld(lo, o + 32)); st(lo, o + 32, l1)
    x += 64

proc padRow(p: Bytes, w: int) {.avx2.} =
  ## Replica as pontas: 64 bytes antes e 96 depois.
  let l = set1b(cint(p[0]))
  let r = set1b(cint(p[w - 1]))
  st(p, -64, l); st(p, -32, l)
  st(p, w, r); st(p, w + 32, r); st(p, w + 64, r)

proc save96(p, q: Bytes) {.avx2.} =
  let (a, b, c) = (ld(p, 0), ld(p, 32), ld(p, 64))
  st(q, 0, a); st(q, 32, b); st(q, 64, c)

proc zeroFrame(n: int) =
  var left = n
  let buf = arena(65536)
  while left > 0:
    let k = min(left, 65536)
    readFull(buf, k)
    fillVec(buf, 0, k)
    writeFull(buf, k)
    left -= k

proc contrastFrame*(w, h, r: int) =
  if r == 0:
    zeroFrame(w * h)
    return
  let size = 2 * r + 1
  let steps = plan(size)
  let stride = (w + 63) and not 63
  let slots = min(size, h)
  let inRows = min(h, max(1, 16384 div w))
  let outRows = min(h, max(1, 16384 div w))
  let inLen = 64 + inRows * w + 128
  let outLen = outRows * w + 64
  let wide = stride + 256
  let base = arena(inLen + outLen + 2 * slots * stride + 5 * stride + 2 * wide + 96)
  let raw = base +! 64
  let outBuf = base +! inLen
  let hi = outBuf +! outLen
  let lo = hi +! (slots * stride)
  let preHi = lo +! (slots * stride)
  let preLo = preHi +! stride
  let idHi = preLo +! stride   # elementos neutros de max e min
  let idLo = idHi +! stride
  let scrap = idLo +! stride
  let tmpHi = scrap +! stride
  let tmpLo = tmpHi +! wide
  let saved = tmpLo +! wide
  fillVec(idHi, 0, stride)
  fillVec(idLo, 255, stride)

  var loaded, used, made = 0  # linhas no lote de entrada e no de saída
  var got = 0
  var slot = 0                # posição dentro do bloco corrente
  var last = 0                # última linha real do bloco anterior
  for t in 0 ..< h + r:
    var newHi = idHi
    var newLo = idLo
    if t < h:
      if used == loaded:
        loaded = min(inRows, h - got)
        readFull(raw, loaded * w)
        got += loaded
        used = 0
      let p = raw +! (used * w)
      inc used
      newHi = hi +! (slot * stride)
      newLo = lo +! (slot * stride)
      save96(p +! w, saved)
      padRow(p, w)
      var srcHi = p +! (-r)
      var srcLo = srcHi
      for i in 0 ..< steps.len:
        let (k, sz, reach) = steps[i]
        let final = i == steps.len - 1
        let dh = if final: newHi else: tmpHi
        let dl = if final: newLo else: tmpLo
        let n = w + size - reach
        if i == 0:
          case k
          of 2: first2(srcHi, srcLo, dh, dl, sz, reach, n)
          of 3: first3(srcHi, srcLo, dh, dl, sz, reach, n)
          else: first4(srcHi, srcLo, dh, dl, sz, reach, n)
        else:
          case k
          of 2: next2(srcHi, srcLo, dh, dl, sz, reach, n)
          of 3: next3(srcHi, srcLo, dh, dl, sz, reach, n)
          else: next4(srcHi, srcLo, dh, dl, sz, reach, n)
        srcHi = tmpHi
        srcLo = tmpLo
      save96(saved, p +! w)
    # Sufixo do bloco anterior a partir da linha seguinte a esta posição.
    let hasSuf = t >= size and slot + 1 < size
    let sh = if hasSuf: hi +! ((slot + 1) * stride) else: idHi
    let sl = if hasSuf: lo +! ((slot + 1) * stride) else: idLo
    let ph = if slot == 0: idHi else: preHi
    let pl = if slot == 0: idLo else: preLo
    let dst = if t >= r: outBuf +! (made * w) else: scrap
    combine(ph, pl, preHi, preLo, newHi, newLo, sh, sl, dst, w)
    if t >= r:
      inc made
      if made == outRows:
        writeFull(outBuf, made * w)
        made = 0
    inc slot
    if slot == size:
      slot = 0
      last = min(size, h - (t + 1 - size))
      if t + 1 < h + r and last > 0: suffixes(hi, lo, stride, last)
  if made > 0: writeFull(outBuf, made * w)
