## Distância Manhattan ao zero mais próximo, saturada em 255 (AVX2).
## Separável: horizontal por faixas de 32 linhas transpostas (em registrador),
## descida fundida à transposição de volta e subida por tiras de colunas.
## Janela em anel: só 254 linhas à frente são necessárias para fechar uma linha.
import std/macros
import io, simd

const
  Stride = 2048      ## passo constante do anel: endereços viram imediatos
  RingBytes = 720896 ## + 32*2048 de rascunho = 768 KB no máximo
  Reach = 254        ## linhas à frente que ainda podem alterar uma linha

type V = M256i

proc memset(p: pointer, c: cint, n: int) {.importc, header: "<string.h>".}

template at(p: uint): pointer = cast[pointer](p)
template ld(p: uint): V = mm256_loadu_si256(at(p))
template st(p: uint, v: V) = mm256_storeu_si256(at(p), v)
template pair(lo, hi: uint): V =
  mm256_inserti128_si256(mm256_castsi128_si256(mm_loadu_si128(at(lo))),
                         mm_loadu_si128(at(hi)), 1)

macro transpose16(load, sink: untyped): untyped =
  ## Transpõe 16x16 bytes em cada metade (unpack 8/16/32/64). `load(i)` fornece a
  ## linha i; `sink(j, v)` recebe a coluna j em ordem. A ordem das instruções
  ## (dois grupos de 8 linhas) mantém quase tudo em registradores.
  result = newStmtList()
  let body = result
  proc emit(op: NimNode, a, b: NimNode): NimNode =
    result = genSym(nskLet, "v")
    body.add newLetStmt(result, newCall(op, a, b))
  let
    lo8 = bindSym"mm256_unpacklo_epi8"
    hi8 = bindSym"mm256_unpackhi_epi8"
    lo16 = bindSym"mm256_unpacklo_epi16"
    hi16 = bindSym"mm256_unpackhi_epi16"
    lo32 = bindSym"mm256_unpacklo_epi32"
    hi32 = bindSym"mm256_unpackhi_epi32"
    lo64 = bindSym"mm256_unpacklo_epi64"
    hi64 = bindSym"mm256_unpackhi_epi64"
  var c: array[2, array[8, NimNode]]
  for g in 0 ..< 2:
    var a, b: array[8, NimNode]
    for i in 0 ..< 4:
      var r: array[2, NimNode]
      for k in 0 ..< 2:
        r[k] = genSym(nskLet, "r")
        body.add newLetStmt(r[k], newCall(load, newLit(8*g + 2*i + k)))
      a[2*i] = emit(lo8, r[0], r[1])
      a[2*i+1] = emit(hi8, r[0], r[1])
    for h in 0 ..< 2: # quatro linhas por vez
      let q = 4*h
      b[q] = emit(lo16, a[q], a[q+2])
      b[q+1] = emit(hi16, a[q], a[q+2])
      b[q+2] = emit(lo16, a[q+1], a[q+3])
      b[q+3] = emit(hi16, a[q+1], a[q+3])
    for i in 0 ..< 4:
      c[g][2*i] = emit(lo32, b[i], b[i+4])
      c[g][2*i+1] = emit(hi32, b[i], b[i+4])
  for k in 0 ..< 8:
    let u = emit(lo64, c[0][k], c[1][k])
    body.add newCall(sink, newLit(2*k), u)
    let v = emit(hi64, c[0][k], c[1][k])
    body.add newCall(sink, newLit(2*k+1), v)
  result = newBlockStmt(result)

proc hasSource(p: uint): bool {.inline.} =
  ## Há zero no bloco 32x32?
  let zero = mm256_setzero_si256()
  var q = p
  var m = ld(q)
  for i in 1 ..< 4:
    q += uint(Stride)
    m = mm256_min_epu8(m, ld(q))
  if mm256_movemask_epi8(mm256_cmpeq_epi8(m, zero)) != 0: return true
  for i in 0 ..< 7:
    let a = mm256_min_epu8(ld(q + uint(Stride)), ld(q + 2*uint(Stride)))
    let b = mm256_min_epu8(ld(q + 3*uint(Stride)), ld(q + 4*uint(Stride)))
    m = mm256_min_epu8(m, mm256_min_epu8(a, b))
    q += 4*uint(Stride)
  mm256_movemask_epi8(mm256_cmpeq_epi8(m, zero)) != 0

proc strip(rows: uint, blocks: int, prevRow: uint, t, u: uint) =
  ## 32 linhas contíguas a partir de `rows`: entrada crua -> min(horizontal,
  ## linha de cima + 1). `prevRow` = 0 se não há linha acima.
  let
    zero = mm256_setzero_si256()
    one = mm256_set1_epi8(1)
    all = mm256_set1_epi8(-1)
  var mask = 0'u64
  for b in 0 ..< blocks:
    if hasSource(rows + uint(b) * 32): mask = mask or (1'u64 shl b)

  if mask == 0: # faixa sem fontes: só a descida
    for b in 0 ..< blocks:
      let x = uint(b) * 32
      var prev = if prevRow == 0: all else: ld(prevRow + x)
      var q = rows + x
      for k in 0 ..< 32:
        prev = mm256_adds_epu8(prev, one)
        st(q, prev)
        q += uint(Stride)
    return

  # ida (esquerda -> direita)
  var acc = all
  for b in 0 ..< blocks:
    let src = rows + uint(b) * 32
    let dst = t + uint(b) * 1024
    if (mask and (1'u64 shl b)) != 0:
      for half in 0 ..< 2:
        let s = src + uint(half) * 16
        let d = dst + uint(half) * 512
        template load(i: static[int]): V =
          pair(s + uint(i) * uint(Stride), s + uint(i + 16) * uint(Stride))
        template sink(j: static[int], v: V) =
          acc = mm256_andnot_si256(mm256_cmpeq_epi8(v, zero), mm256_adds_epu8(acc, one))
          st(d + uint(j) * 32, acc)
        transpose16(load, sink)
    else:
      var q = dst
      for j in 0 ..< 32:
        acc = mm256_adds_epu8(acc, one)
        st(q, acc)
        q += 32

  # volta (direita -> esquerda), transposição inversa e descida
  acc = all
  for b in countdown(blocks - 1, 0):
    let src = t + uint(b) * 1024
    # já grava no formato da transposição inversa: u[j] = [col j | col j+16],
    # primeiro as linhas 0..15 e, 512 bytes adiante, as linhas 16..31
    for side in countdown(1, 0):
      var q = src + uint(side) * 512 + 512
      var d = u + uint(side) * 16 + 512
      for j in 0 ..< 4:
        q -= 128
        d -= 128
        template back(k: static[int]) =
          acc = mm256_min_epu8(mm256_adds_epu8(acc, one), ld(q + k * 32))
          mm_storeu_si128(at(d + k * 32), mm256_castsi256_si128(acc))
          mm_storeu_si128(at(d + k * 32 + 512), mm256_extracti128_si256(acc, 1))
        back(3)
        back(2)
        back(1)
        back(0)
    let x = uint(b) * 32
    var prev = if prevRow == 0: all else: ld(prevRow + x)
    var dst = rows + x
    for half in 0 ..< 2:
      let s = u + uint(half) * 512
      template load(i: static[int]): V = mm256_load_si256(at(s + uint(i) * 32))
      template sink(j: static[int], v: V) =
        prev = mm256_min_epu8(v, mm256_adds_epu8(prev, one))
        st(dst, prev)
        dst += uint(Stride)
      transpose16(load, sink)

# Subida. A linha lógica y mora em base + (y mod cap)*stride.
proc upStrip[n: static[int]](base: uint, cap, first, top, last: int, x: uint) =
  ## Sobe uma tira de n*32 colunas da linha `last` até `first`; acima de `top`
  ## para na primeira linha conferida que não muda (nada acima mudaria).
  ## A linha de baixo é lida direto do anel (3 instruções por vetor, sem cópias).
  const stride = uint(Stride)
  let one = mm256_set1_epi8(1)
  var y = last
  var slot = y mod cap
  var p = base + uint(slot) * stride + x
  var q = p # linha de baixo
  template step(k: static[int]) =
    when k < n:
      st(p + k * 32, mm256_min_epu8(mm256_adds_epu8(ld(q + k * 32), one), ld(p + k * 32)))
  template stepAll() =
    step(0); step(1); step(2); step(3)
    step(4); step(5); step(6); step(7)
  template prevRowStep() =
    q = p
    dec y
    if slot == 0:
      slot = cap - 1
      p += uint(cap - 1) * stride
    else:
      dec slot
      p -= stride
  # dentro do bloco novo: sem conferência
  while y > top:
    if slot == 0: # linha que dá a volta no anel
      prevRowStep()
      stepAll()
    else:
      let run = min(y - top, slot)
      template below() =
        q = p
        p -= stride
        stepAll()
      for i in 0 ..< run shr 1:
        below()
        below()
      if (run and 1) != 0: below()
      y -= run
      slot -= run
  # acima: confere a 1a linha e depois uma a cada 8
  var until = 1
  while y > first:
    prevRowStep()
    dec until
    if until == 0:
      until = 8
      var diff = mm256_setzero_si256()
      template check(k: static[int]) =
        when k < n:
          let old = ld(p + k * 32)
          let v = mm256_min_epu8(mm256_adds_epu8(ld(q + k * 32), one), old)
          st(p + k * 32, v)
          diff = mm256_or_si256(diff, mm256_xor_si256(v, old))
      check(0); check(1); check(2); check(3)
      check(4); check(5); check(6); check(7)
      if mm256_testz_si256(diff, diff) != 0: break
    else:
      stepAll()

proc up(base: uint, width: uint, cap, first, top, last: int) =
  var x = 0'u
  while x + 256 <= width:
    upStrip[8](base, cap, first, top, last, x)
    x += 256
  while x + 128 <= width:
    upStrip[4](base, cap, first, top, last, x)
    x += 128
  while x < width:
    upStrip[1](base, cap, first, top, last, x)
    x += 32

proc runOp5*(w, h: int) =
  let
    width = (w + 31) and not 31
    paddedH = (h + 31) and not 31
    cap = min(paddedH, RingBytes div Stride)
    batch = if cap == paddedH: cap else: cap - 256
    ring = arena(cap * Stride + width * 32 + 1024)
    base = cast[uint](ring)
    t = base + uint(cap * Stride)
    u = t + uint(width * 32) # 1 KB para a transposição inversa
  var
    done = 0    # linhas lidas e processadas
    emitted = 0
  template row(y: int): uint = base + uint((y mod cap) * Stride)
  while done < h:
    let stop = min(h, done + batch)
    var y = done
    while y < stop:
      let n = min(32, h - y)
      let r = row(y)
      readRows(at(r), Stride, w, n)
      # folga à direita e linhas além de h: "sem fonte"
      if w < width:
        for i in 0 ..< n:
          memset(at(r + uint(i * Stride + w)), 1, width - w)
      if n < 32:
        memset(at(r + uint(n * Stride)), 1, (32 - n) * Stride)
      strip(r, width shr 5, if y == 0: 0'u else: row(y - 1), t, u)
      y += n
    up(base, uint(width), cap, emitted, done, stop - 1)
    done = stop
    let ready = if done == h: h else: max(emitted, done - Reach)
    while emitted < ready:
      let slot = emitted mod cap
      let n = min(ready - emitted, cap - slot)
      writeRows(at(row(emitted)), Stride, w, n)
      emitted += n
