## Operação 2: média recortada com somas em 16 bits, colunas pares e ímpares em
## vetores separados. q = piso((S + piso(n/2)) / n), empate para cima.
##
## Divisão exata: com s = piso(log2(n-1)), m = arredonda(2^(16+s)/n) e rd = 1 se
## m ficou abaixo do quociente real, piso(u/n) = ((u+rd)*m >> 16) >> s para todo
## u + rd < 65536. O segundo deslocamento é um mulhi por sh = 2^(16-s).
import std/bitops
import simd, cameraio, vecutil

# Só os procedimentos marcados usam AVX2; main.nim confere a CPU antes.
{.pragma: avx2, raises: [], codegenDecl: "__attribute__((target(\"avx2\"), noinline)) $# $#$#".}

const
  Pad = 96 # palavras de folga de cada lado dos vetores por coluna
  Lane = 1024 + 2 * Pad # palavras por vetor; constante poupa registradores
  # Tabelas por coluna: um registro por bloco de 32 pixels, com um vetor de
  # colunas pares e outro de ímpares por campo.
  FAdd = 0
  FM = 1
  FSh = 2
  FN = 3
  FB = 4   # colunas presentes na janela
  FOff = 5 # piso(n/2) + rd
  FLim = 6 # maior D + bias*n aceito em `checked` (um só vetor, por par)
  RecSize = 7 * 64

type Blur = object
  w, h, r: int
  rec: Bytes

template vec(rec: Bytes, x, field, parity: int): V =
  ld(rec, x * (RecSize div 32) + field * 64 + parity * 32)

template cell(rec: Bytes, x, field: int): uint16 =
  cast[ptr uint16](rec +! (x shr 5 * RecSize + field * 64 + (x and 1) * 32 +
                           (x and 30)))[]

proc magic(n: int): tuple[m, sh, rd: int] =
  if n == 2: return (65535, 32768, 1)
  let s = 31 - countLeadingZeroBits(uint32(n - 1))
  let top = 1 shl (16 + s)
  let m = (top + n div 2) div n
  (m, 1 shl (16 - s), if m * n < top: 1 else: 0)

template wrapLimit(rows, bias: int): int = max(256 - bias * rows, 0)
  ## Quedas maiores que bias*n dão a volta e aparecem acima de
  ## 65470 - wrapLimit*b; até lá a comparação sem sinal é confiável.

proc fillRecords(rec: Bytes, lo, hi, add, m, sh, n, off, lim: int) {.avx2.} =
  let (va, vm, vs) = (set1w(cint(add)), set1w(cint(m)), set1w(cint(sh)))
  let (vn, vo, vl) = (set1w(cint(n)), set1w(cint(off)), set1w(cint(lim)))
  for v in lo ..< hi:
    let q = rec +! (v * RecSize)
    st(q, FAdd * 64, va); st(q, FAdd * 64 + 32, va)
    st(q, FM * 64, vm); st(q, FM * 64 + 32, vm)
    st(q, FSh * 64, vs); st(q, FSh * 64 + 32, vs)
    st(q, FN * 64, vn); st(q, FN * 64 + 32, vn)
    st(q, FOff * 64, vo); st(q, FOff * 64 + 32, vo)
    st(q, FLim * 64, vl)

proc fillB(rec: Bytes, count, b: int) {.avx2.} =
  let vb = set1w(cint(b))
  for v in 0 ..< count:
    st(rec, v * RecSize + FB * 64, vb)
    st(rec, v * RecSize + FB * 64 + 32, vb)

proc mixedRecords(rec: Bytes, lo, hi, rows, bias: int) {.avx2.} =
  ## Registros com larguras de janela variadas: magic() vetorial.
  let z = zero()
  let expo = set1d(0x7f800000)
  let two16 = set1f(65536)
  template half(v: V, m, sh, rd: untyped) =
    let pw = iAsF(vand(fAsI(cvtdf(addd(v, set1d(-1)))), expo))
    let top = mulf(pw, two16)
    let m = cvtfd(divf(top, cvtdf(v)))
    let sh = cvtfd(divf(two16, pw))
    let rd = srld(gtd(cvtfd(top), mullod(m, v)), 31)
  for v in lo * 2 ..< hi * 2:
    let q = rec +! (v shr 1 * RecSize + (v and 1) * 32)
    let n = mullow(ld(q, FB * 64), set1w(cint(rows)))
    half(unpacklow(n, z), m0, sh0, rd0)
    half(unpackhiw(n, z), m1, sh1, rd1)
    st(q, FN * 64, n)
    st(q, FM * 64, packusd(m0, m1))
    st(q, FSh * 64, packusd(sh0, sh1))
    let off = addw(srlw(n, 1), packusd(rd0, rd1))
    let delta = subw(off, ld(q, FOff * 64))
    st(q, FOff * 64, off)
    st(q, FAdd * 64, addw(delta, mullow(n, set1w(cint(bias)))))
    # Saturar em 65535 não muda o quociente se D + bias*n < piso(65534/n)*n.
    let whole = mullow(mulhiw(mulhiw(set1w(-2), packusd(m0, m1)), packusd(sh0, sh1)), n)
    let wrap = subw(set1w(cint(65470)),
                    mullow(ld(q, FB * 64), set1w(cint(wrapLimit(rows, bias)))))
    let lim = minuw(addw(whole, set1w(-1)), wrap)
    if (v and 1) == 0: st(q, FLim * 64, lim)
    else: st(q, FLim * 64 - 32, minuw(lim, ld(q, FLim * 64 - 32)))

proc tables(s: Blur, rows, bias: int) =
  ## Constantes para `rows` linhas presentes na janela.
  ## add = bias*n + variação de off em relação à linha anterior.
  let nv = (s.w + 31) div 32
  # Registros [lo, hi) só têm colunas com janela completa.
  let lo = (s.r + 31) div 32
  let hi = (s.w - s.r) div 32
  if s.w <= 2 * s.r or hi <= lo:
    mixedRecords(s.rec, 0, nv, rows, bias)
    return
  let n = rows * (2 * s.r + 1)
  let (m, sh, rd) = magic(n)
  let off = n div 2 + rd
  let old = int(cell(s.rec, lo * 32, FOff))
  mixedRecords(s.rec, 0, lo, rows, bias)
  fillRecords(s.rec, lo, hi, bias * n + off - old, m, sh, n, off,
              min(65534 div n * n - 1, 65470 - wrapLimit(rows, bias) * (2 * s.r + 1)))
  mixedRecords(s.rec, hi, nv, rows, bias)

proc smallTables(s: Blur, rows: int) =
  ## Variante de raios pequenos (n pode ser 2): add = off.
  let n = rows * (2 * s.r + 1)
  let c = magic(n)
  fillRecords(s.rec, 0, (s.w + 31) div 32, n div 2 + c.rd, c.m, c.sh, n, 0, 0)
  for d in 0 ..< s.r:
    let n = rows * (s.r + 1 + d)
    let c = magic(n)
    for x in [d, s.w - 1 - d]:
      cell(s.rec, x, FM) = uint16(c.m)
      cell(s.rec, x, FSh) = uint16(c.sh)
      cell(s.rec, x, FAdd) = uint16(n div 2 + c.rd)

proc updateColumns(ce: Words, added, dropped: Bytes, w: int) {.avx2.} =
  ## Somas verticais (pares, ímpares) e soma cj[k] = C[2k] + C[2k+1].
  let co = ce +! Lane
  let cj = ce +! 2 * Lane
  let low = set1w(255)
  vloop(x, w):
    let a = ld(added, x)
    let b = ld(dropped, x)
    let e = addw(subw(vand(a, low), vand(b, low)), lw(ce, x))
    let o = addw(subw(srlw(a, 8), srlw(b, 8)), lw(co, x))
    sw(ce, x, e)
    sw(co, x, o)
    sw(cj, x, addw(e, o))
  # Fora da imagem as colunas somam zero.
  st(ce, (w + 1) shr 1, zero())
  st(co, w shr 1, zero())
  st(cj, (w + 1) shr 1, zero())
  if (w and 1) != 0: cj[w shr 1] = ce[w shr 1]

template smallBody(r: static int) =
  let rec = s.rec
  let co = ce +! Lane
  let cj = ce +! 2 * Lane
  vloop(x, s.w):
    const h = r div 2
    # Parte comum às janelas de 2k e 2k+1: colunas 2k-r+1 .. 2k+r.
    when (r and 1) == 1:
      var sum = lw(cj, x, -h)
      unroll(i, 2 * h): sum = addw(sum, lw(cj, x, 1 - h + i))
      let e = addw(sum, lw(co, x, -h - 1))
      let o = addw(sum, lw(ce, x, h + 1))
    else:
      var sum = addw(lw(co, x, -h), lw(ce, x, h))
      unroll(i, 2 * h - 1): sum = addw(sum, lw(cj, x, 1 - h + i))
      let e = addw(sum, lw(ce, x, -h))
      let o = addw(sum, lw(co, x, h))
    let qe = mulhiw(mulhiw(addw(e, vec(rec, x, FAdd, 0)), vec(rec, x, FM, 0)),
                    vec(rec, x, FSh, 0))
    let qo = mulhiw(mulhiw(addw(o, vec(rec, x, FAdd, 1)), vec(rec, x, FM, 1)),
                    vec(rec, x, FSh, 1))
    st(dst, x, vor(qe, sllw(qo, 8)))

proc small1(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(1)
proc small2(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(2)
proc small3(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(3)
proc small4(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(4)
proc small5(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(5)
proc small6(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(6)
proc small7(s: Blur, ce: Words, dst: Bytes) {.avx2.} = smallBody(7)

proc prefixDiff(pe: Words, added, dropped: Bytes, w, reach: int) {.avx2.} =
  ## P[x] = soma de (added - dropped)[0..x] mod 2^16, constante para x >= w.
  ## O prefixo corre só sobre pares; as posições pares saem por subtração.
  let po = pe +! Lane
  let one = set1b(1)
  var tab {.noinit.}: array[16, uint8]
  unroll(i, 8):
    tab[2*i] = 14
    tab[2*i+1] = 15
  let top = ldTab(tab)
  var carry = zero()
  vloop(x, w):
    let a = ld(added, x)
    let b = ld(dropped, x)
    var t = subw(maddubs(a, one), maddubs(b, one))
    t = addw(t, bslli(t, 2))
    t = addw(t, bslli(t, 4))
    t = addw(t, bslli(t, 8))
    let last = shufb(t, top)
    t = addw(addw(t, perm2x128(last, last, 0x08)), carry)
    carry = shufb(perm4x64(t, 0xff), top)
    sw(po, x, t)
    sw(pe, x, subw(t, subw(srlw(a, 8), srlw(b, 8))))
  let total = set1w(cint(if (w and 1) == 0: po[w shr 1 - 1] else: pe[w shr 1]))
  var k = w shr 1
  if (w and 1) != 0:
    po[k] = pe[k]
    inc k
  while k < reach:
    st(po, k, total)
    st(pe, k, total)
    k += 16

type Edge = object
  ## P[x+r] e P[x-r-1] para x par (E) e ímpar (O), já na paridade certa.
  hiE, loE, hiO, loO: Words

template updateBody(change: static int, checked: static bool) =
  ## Resto invariante: rem = S + off - q*n em [rd, n + rd). Ao trocar uma linha,
  ## u = rem + D + bias*n cabe em 16 bits e piso(u/n) - bias corrige q.
  ## change = +1/-1: a janela ganhou/perdeu uma linha e n muda junto.
  ## checked: a soma satura; a linha só vale se todo D + bias*n <= FLim.
  let bias8 = set1b(cint(bias))
  let rec = s.rec
  let w = s.w
  let up = dst +! (-w)
  let (hiE, loE, hiO, loO) = (d.hiE, d.loE, d.hiO, d.loO)
  when change != 0:
    let low = set1w(255)
  when checked:
    var over = zero()
  vloop(x, w):
    let prev = ld(up, x)
    var de = subw(lw(hiE, x), lw(loE, x))
    var dd = subw(lw(hiO, x), lw(loO, x))
    when change > 0:
      de = subw(de, mullow(vand(prev, low), vec(rec, x, FB, 0)))
      dd = subw(dd, mullow(srlw(prev, 8), vec(rec, x, FB, 1)))
    elif change < 0:
      de = addw(de, mullow(vand(prev, low), vec(rec, x, FB, 0)))
      dd = addw(dd, mullow(srlw(prev, 8), vec(rec, x, FB, 1)))
    de = addw(de, vec(rec, x, FAdd, 0))
    dd = addw(dd, vec(rec, x, FAdd, 1))
    let ue = addw(de, ld(remIn, 2 * x))
    let uo = addw(dd, ld(remIn, 2 * x + 32))
    when checked:
      over = vor(over, subsuw(maxuw(de, dd), vec(rec, x, FLim, 0)))
      let ve = addsuw(de, ld(remIn, 2 * x))
      let vo = addsuw(dd, ld(remIn, 2 * x + 32))
    else:
      let ve = ue
      let vo = uo
    let fe = mulhiw(mulhiw(ve, vec(rec, x, FM, 0)), vec(rec, x, FSh, 0))
    let fo = mulhiw(mulhiw(vo, vec(rec, x, FM, 1)), vec(rec, x, FSh, 1))
    st(remOut, 2 * x, subw(ue, mullow(fe, vec(rec, x, FN, 0))))
    st(remOut, 2 * x + 32, subw(uo, mullow(fo, vec(rec, x, FN, 1))))
    st(dst, x, subb(addb(vor(fe, sllw(fo, 8)), prev), bias8))
  when checked:
    result = testz(over, over) == 0

proc keepU(s: Blur, d: Edge, remIn, remOut, dst: Bytes,
           bias: int): bool {.avx2.} = updateBody(0, false)
proc growU(s: Blur, d: Edge, remIn, remOut, dst: Bytes,
           bias: int): bool {.avx2.} = updateBody(1, false)
proc dropU(s: Blur, d: Edge, remIn, remOut, dst: Bytes,
           bias: int): bool {.avx2.} = updateBody(-1, false)
proc keepC(s: Blur, d: Edge, remIn, remOut, dst: Bytes,
           bias: int): bool {.avx2.} = updateBody(0, true)
proc growC(s: Blur, d: Edge, remIn, remOut, dst: Bytes,
           bias: int): bool {.avx2.} = updateBody(1, true)
proc dropC(s: Blur, d: Edge, remIn, remOut, dst: Bytes,
           bias: int): bool {.avx2.} = updateBody(-1, true)

template remAt(p: Bytes, x: int): uint16 =
  cast[ptr uint16](p +! (x shr 5 * 64 + (x and 1) * 32 + (x and 30)))[]

proc exactRow(s: Blur, d: Edge, remIn, remOut, dst: Bytes, bias, change: int) =
  ## Refaz com inteiros largos uma linha cujo salto não coube em 16 bits.
  let up = dst +! (-s.w)
  for x in 0 ..< s.w:
    let k = x shr 1
    let raw = if (x and 1) == 0: d.hiE[k] - d.loE[k] else: d.hiO[k] - d.loO[k]
    let n = int(cell(s.rec, x, FN))
    let step = int(cast[int16](raw)) - change * int(up[x]) * int(cell(s.rec, x, FB))
    let add = int(cast[int16](cell(s.rec, x, FAdd) - uint16(bias * n)))
    let rd = int(cell(s.rec, x, FOff)) - n div 2
    # v = S + rd + piso(n/2) - q*n, com q da linha anterior
    let v = int(remAt(remIn, x)) + step + add
    var f = (v - rd) div n
    if (v - rd) - f * n < 0: dec f
    remAt(remOut, x) = uint16(v - f * n)
    dst[x] = uint8(int(up[x]) + f)

proc addRow(c: Words, p: Bytes, w: int) {.avx2.} =
  var x = 0
  while x < w:
    st(c, x, addw(ldExt(p, x), ld(c, x)))
    x += 16

proc firstRow(s: Blur, col: Words, rem, dst: Bytes) =
  ## Linha 0 a partir das somas de coluna, nulas fora de [0, w).
  var lead = col +! s.r
  var trail = col +! (-s.r - 1)
  var (rec, rem, dst) = (s.rec, rem, dst)
  var sum = 0'u32
  for x in 0 ..< s.r: sum += uint32(col[x])
  template pixel(j: int) =
    sum += uint32(lead[j]) - uint32(trail[j])
    let cellAt = (j and 1) * 32 + (j and 30)
    let n = uint32(cast[ptr uint16](rec +! (FN * 64 + cellAt))[])
    let q = (sum + n shr 1) div n
    dst[j] = uint8(q)
    cast[ptr uint16](rem +! cellAt)[] =
      uint16((sum - q * n) and 0xffff) + cast[ptr uint16](rec +! (FOff * 64 + cellAt))[]
  for _ in 0 ..< (s.w + 31) div 32:
    var j = 0
    while j < 32:
      pixel(j)
      pixel(j + 1)
      j += 2
    lead = lead +! 32
    trail = trail +! 32
    rec = rec +! RecSize
    rem = rem +! 64
    dst = dst +! 32

proc copyFrame(w, h: int) =
  var left = w * h
  let buf = arena(min(left, 65536))
  while left > 0:
    let n = min(left, 65536)
    readFull(buf, n)
    writeFull(buf, n)
    left -= n

proc blurFrame*(w, h, r: int) =
  if r == 0:
    copyFrame(w, h)
    return
  # Anel de entrada: a linha que sai e a que entra convivem, mais um lote.
  let batch = max(8, 16384 div w)
  let ringRows = min(h, 2 * r + 2 + batch)
  let outRows = min(h, max(8, 16384 div w))
  let wide = (w + 31) and not 31
  let ringLen = ringRows * w + 64
  let zeroLen = w + 64
  let outLen = (outRows + 1) * w + 64
  let recLen = wide * (RecSize div 32)
  let base = arena(ringLen + zeroLen + outLen + recLen + 4 * wide + 3 * Lane * 2)
  let ring = base
  let none = ring +! ringLen
  let outBuf = none +! zeroLen
  let s = Blur(w: w, h: h, r: r, rec: outBuf +! outLen)
  var remIn = s.rec +! recLen
  var remOut = remIn +! 2 * wide
  let lanes = cast[Words](remOut +! 2 * wide) +! Pad
  fillVec(none, 0, w + 32)

  # Fornece ponteiros para linhas de entrada, lendo em lotes conforme preciso.
  var avail = 0
  template row(y, oldest: int): Bytes =
    if y >= avail:
      let slot = avail mod ringRows
      let room = ringRows - (avail - oldest)
      let n = min(min(room, ringRows - slot), h - avail)
      readFull(ring +! (slot * w), n * w)
      avail += n
    ring +! (y mod ringRows * w)

  var dst = outBuf +! w
  let outEnd = dst +! (outRows * w)
  template emit() =
    dst = dst +! w
    if dst == outEnd:
      writeFull(outBuf +! w, outRows * w)
      copyVec(outBuf, dst +! (-w), w)
      dst = outBuf +! w
  template rowsAt(y: int): int = min(y + r, h - 1) - max(y - r, 0) + 1
  template swapped(y: int): (Bytes, Bytes) =
    ## Linha que entra e linha que sai ao descer para y (nulas fora da imagem).
    let old = y - r - 1
    let a = if y + r < h: row(y + r, max(old, 0)) else: none
    let b = if old >= 0: row(old, old) else: none
    (a, b)

  if r <= 7:
    let ce = lanes # pares, ímpares e soma de vizinhos, nessa ordem
    fillVec(cast[Bytes](lanes +! (-Pad)), 0, 3 * Lane * 2 - 32)
    for y in 0 ..< min(r, h): updateColumns(ce, row(y, 0), none, w)
    var rows = -1
    for y in 0 ..< h:
      let (a, b) = swapped(y)
      updateColumns(ce, a, b, w)
      if rowsAt(y) != rows:
        rows = rowsAt(y)
        smallTables(s, rows)
      case r
      of 1: small1(s, ce, dst)
      of 2: small2(s, ce, dst)
      of 3: small3(s, ce, dst)
      of 4: small4(s, ce, dst)
      of 5: small5(s, ce, dst)
      of 6: small6(s, ce, dst)
      else: small7(s, ce, dst)
      emit()
  else:
    let (pe, po) = (lanes, lanes +! Lane)
    # x+r e x-r-1 têm paridades opostas entre si.
    let g = r div 2
    let d =
      if (r and 1) == 0:
        Edge(hiE: pe +! g, loE: po +! (-g - 1), hiO: po +! g, loO: pe +! (-g))
      else:
        Edge(hiE: po +! g, loE: pe +! (-g - 1), hiO: pe +! (g + 1), loO: po +! (-g - 1))
    let reach = wide div 2 + g + 2
    let bmax = min(2 * r + 1, w)
    # Larguras de janela; o interior é constante.
    template setB(x: int) =
      let c = min(x, w - 1)
      cell(s.rec, x, FB) = uint16(min(c + r, w - 1) - max(c - r, 0) + 1)
    if w <= 2 * r + 32:
      for x in 0 ..< wide: setB(x)
    else:
      fillB(s.rec, wide div 32, 2 * r + 1)
      for x in 0 ..< r: setB(x)
      for x in w - r ..< wide: setB(x)
    var rows = rowsAt(0)
    # Primeira linha direto das somas de coluna, em espaço emprestado de pe/po.
    let col = lanes
    let borrowed = cast[Bytes](lanes +! (-Pad))
    fillVec(borrowed, 0, 2 * Lane * 2)
    for y in 0 .. min(r, h - 1): addRow(col, row(y, 0), w)
    fillVec(cast[Bytes](col +! w), 0, 2 * Pad)
    tables(s, rows, 0)
    firstRow(s, col, remIn, dst)
    fillVec(borrowed, 0, 2 * Lane * 2)
    emit()
    var stale = true   # add ainda contém a variação de off da linha anterior
    var bias = 0
    var checked = false
    for y in 1 ..< h:
      let (a, b) = swapped(y)
      let change = rowsAt(y) - rows
      if change != 0 or stale:
        # bias*n cobre a maior queda possível; se o topo não couber em 16 bits,
        # usa um bias menor, satura e confere cada linha contra o limite.
        rows += change
        bias = (256 + rows - 1) div rows
        checked = (bias + 1) * rows * bmax + 256 * bmax + 65 > 65534
        if checked: dec bias
        tables(s, rows, bias)
        stale = change != 0
      prefixDiff(pe, a, b, w, reach)
      if not checked:
        case change
        of 0: discard keepU(s, d, remIn, remOut, dst, bias)
        of 1: discard growU(s, d, remIn, remOut, dst, bias)
        else: discard dropU(s, d, remIn, remOut, dst, bias)
      else:
        let over = case change
          of 0: keepC(s, d, remIn, remOut, dst, bias)
          of 1: growC(s, d, remIn, remOut, dst, bias)
          else: dropC(s, d, remIn, remOut, dst, bias)
        if over: exactRow(s, d, remIn, remOut, dst, bias, change)
      swap(remIn, remOut)
      emit()
  if dst != outBuf +! w: writeFull(outBuf +! w, cast[int](dst) - cast[int](outBuf +! w))
