## Operação 1.
##
## Linhas com filtro 0 ou 1, e com filtro 2 abaixo de uma linha pronta, não
## dependem de nada pendente e saem direto. As demais (média, Paeth e filtro 2
## no meio delas; no fim da sequência ele espera a onda) vão para uma frente de onda de 32 faixas: cada faixa é uma
## linha, um pixel atrás da faixa anterior. No passo t a faixa i trata x = t - i:
##   A = resultado anterior, B = resultado anterior deslocado uma faixa, C = B anterior.
## Uma sequência de linhas pendentes é precedida por uma faixa que só repassa a
## linha pronta acima dela. Os valores da onda ficam complementados: assim
## piso((A+B)/2) é exatamente pavgb, e Paeth é simétrico sob complemento.
import simd, cameraio, vecutil

# Só os procedimentos marcados usam AVX2; main.nim confere a CPU antes.
{.pragma: avx2, raises: [], codegenDecl: "__attribute__((target(\"avx2\"), noinline)) $# $#$#".}

const
  Margin = 128
  RingRows = 64  # linhas filtradas retidas à espera de vaga na onda

proc save(dst: Lanes, x: int, saved: Bytes) {.avx2.} =
  ## Guarda 64 bytes a partir da coluna x de cada faixa.
  for i in 0 ..< 32:
    let p = dst.at(i, x + i)
    let (a, b) = (ld(p, 0), ld(p, 32))
    st(saved, 64 * i, a)
    st(saved, 64 * i + 32, b)

proc restore(dst: Lanes, x: int, saved: Bytes, half: bool) {.avx2.} =
  for i in 0 ..< 32:
    let p = dst.at(i, x + i)
    let (a, b) = (ld(saved, 64 * i), ld(saved, 64 * i + 32))
    st(p, 0, a)
    if not half: st(p, 32, b)

const
  # Bloco de trabalho; um só ponteiro base mantém os endereços constantes.
  WMaskA = 0      # 255 nas faixas cujo filtro ignora o vizinho
  WMaskB = 32
  WMaskC = 64
  WMaskAvg = 96
  WLeft = 128     # A do próximo passo
  WDiag = 160     # C do próximo passo
  WRes = 192      # 16 passos de resíduos
  WRec = WRes + 512 + 64 # 16 passos de resultados, precedidos pelo passo anterior
  WRamp = WRec + 512     # 32 zeros e 32 bytes 255
  WSrc = WRamp + 64      # Lanes dos resíduos
  WDst = WSrc + 256      # Lanes das saídas
  WSaved = WDst + 256
  WorkSize = WSaved + 2048

template stepsBody(hasAvg, hasPaeth, first: static bool) =
  let maskA = ld(work, WMaskA)
  let maskB = ld(work, WMaskB)
  let maskC = ld(work, WMaskC)
  let maskAvg = ld(work, WMaskAvg)
  var a = ld(work, WLeft)
  var c = ld(work, WDiag)
  unroll(i, 16):
    block:
      # A faixa j recebe o resultado da faixa j-1 do passo anterior.
      let b = vor(maskB, ld(work, WRec + 32 * i - 33))
      let am = vor(a, maskA)
      when hasPaeth:
        let cm = vor(c, maskC)
        let lo = minb(am, b)
        let hi = maxb(am, b)
        let x = subsb(cm, lo)
        let y = subsb(hi, cm)
        let mn = minb(x, y)
        let d = subb(maxb(x, y), mn)
        # c quando min(x,y) > |x-y|; senão o extremo mais próximo
        var p = blendv(cm, blendv(hi, lo, eqb(mn, y)), eqb(minb(d, mn), mn))
        c = b
      else:
        var p = vand(am, b)
      when hasAvg: p = blendv(p, avgb(am, b), maskAvg)
      a = subb(p, ld(work, WRes + i * 32))
      when first:
        a = vor(a, ld(work, WRamp + 31 - (t0 + i)))
      st(work, WRec + i * 32, a)
  st(work, WRec - 32, a)
  st(work, WLeft, a)
  st(work, WDiag, c)

proc steps0(work: Bytes) {.avx2.} = stepsBody(false, false, false)
proc stepsP(work: Bytes) {.avx2.} = stepsBody(false, true, false)
proc stepsA(work: Bytes) {.avx2.} = stepsBody(true, false, false)
proc stepsAP(work: Bytes) {.avx2.} = stepsBody(true, true, false)
proc stepsStart(work: Bytes, t0: int) {.avx2.} = stepsBody(true, true, true)

proc prime(work: Bytes) {.avx2.} =
  let ones = set1b(-1)
  st(work, WLeft, ones)
  st(work, WDiag, ones)
  st(work, WRec - 64, ones)
  st(work, WRec - 32, ones)

proc wave(work: Bytes, w: int, hasAvg, hasPaeth: bool) =
  let steps = if hasAvg: (if hasPaeth: stepsAP else: stepsA)
              else: (if hasPaeth: stepsP else: steps0)
  let src = cast[Lanes](work +! WSrc)
  let dst = cast[Lanes](work +! WDst)
  let saved = work +! WSaved
  prime(work)
  # Cada faixa também escreve lixo até 31 colunas antes e 46 depois da linha.
  # Isso cai nas linhas vizinhas, que podem já estar prontas.
  save(dst, -32, saved)
  for t in [0, 16]:
    gather(src, t, work +! WRes)
    stepsStart(work, t)
    scatterNot(work +! WRec, dst, t)
  restore(dst, -32, saved, true)
  let tail = w and not 15
  var t = 32
  while t < w + 31:
    if t == tail: save(dst, w, saved)
    gather(src, t, work +! WRes)
    steps(work)
    scatterNot(work +! WRec, dst, t)
    t += 16
  restore(dst, w, saved, false)

proc readyRow(s, d: Bytes, w, filter: int) {.avx2.} =
  ## Filtros 0, 1 e 2 com a linha de cima (d - w) já pronta.
  case filter
  of 0:
    vloop(x, w): st(d, x, ld(s, x))
  of 2:
    let up = d +! (-w)
    vloop(x, w): st(d, x, addb(ld(up, x), ld(s, x)))
  else:
    var tab {.noinit.}: array[16, uint8]
    unroll(i, 16): tab[i] = 15
    let top = ldTab(tab)
    var carry = zero()
    vloop(x, w):
      var v = ld(s, x)
      v = addb(v, bslli(v, 1))
      v = addb(v, bslli(v, 2))
      v = addb(v, bslli(v, 4))
      v = addb(v, bslli(v, 8))
      let last = shufb(v, top)
      v = addb(addb(v, perm2x128(last, last, 0x08)), carry)
      carry = shufb(perm4x64(v, 0xff), top)
      st(d, x, v)

proc lateRow(s, d: Bytes, w: int) {.avx2.} =
  ## Filtro 2 depois da onda: a linha de baixo já existe e é preservada.
  let keep = ld(d, w)
  let up = d +! (-w)
  vloop(x, w): st(d, x, addb(ld(up, x), ld(s, x)))
  st(d, w, keep)

proc unfilterFrame*(w, h: int) =
  let ringRows = min(h, RingRows)
  let inLen = Margin + ringRows * (w + 1) + Margin
  let outLen = Margin + (ringRows + 1) * w + Margin
  let base = arena(inLen + outLen + Margin + w + Margin + WorkSize)
  let ring = base +! Margin
  let above = ring +! (ringRows * (w + 1) + 2 * Margin) # última linha pronta
  let dst = above +! w
  let spare = dst +! (ringRows * w + 2 * Margin)        # faixas sem uso
  let work = spare +! (w + Margin)
  let srcLanes = cast[Lanes](work +! WSrc)
  let dstLanes = cast[Lanes](work +! WDst)
  for i in 0 ..< 32:
    work[WRamp + i] = 0
    work[WRamp + 32 + i] = 255
  fillVec(above, 0, w)
  var y, got = 0
  while y < h:
    # Completa o anel com linhas contíguas (em até duas leituras).
    let target = min(h, y + ringRows)
    while got < target:
      let slot = got mod ringRows
      let n = min(target - got, ringRows - slot)
      readFull(ring +! (slot * (w + 1)), n * (w + 1))
      got += n
    var lanes, kinds, n = 0
    var aboveReady = true
    template lane(src, dst: Bytes, filter: int) =
      srcLanes[lanes] = cast[int](src) - lanes
      dstLanes[lanes] = cast[int](dst) - lanes
      work[WMaskA + lanes] = if filter in {1, 3, 4}: 0 else: 255
      work[WMaskB + lanes] = if filter in {2, 3, 4}: 0 else: 255
      work[WMaskC + lanes] = if filter == 4: 0 else: 255
      work[WMaskAvg + lanes] = if filter == 3: 255 else: 0
      kinds = kinds or (1 shl filter)
      inc lanes
    template line(i: int): Bytes = ring +! ((y + i) mod ringRows * (w + 1))
    var late {.noinit.}: array[RingRows, uint8]
    var lateCount = 0
    while y + n < target:
      let s = line(n)
      let d = dst +! (n * w)
      let filter = int(s[0])
      if filter <= 1 or (filter == 2 and aboveReady):
        readyRow(s +! 1, d, w, filter)
        aboveReady = true
      else:
        if filter == 2:
          # Filtros 2 no fim da sequência pendente esperam a onda terminar.
          var e = n + 1
          while y + e < target and line(e)[0] == 2: inc e
          if y + e == h or (y + e < target and line(e)[0] < 2):
            while n < e:
              late[lateCount] = uint8(n)
              inc lateCount
              inc n
            continue
        if lanes + ord(aboveReady) > 31: break
        if aboveReady: lane(d +! (-w), d +! (-w), 0)
        lane(s +! 1, d, filter)
        aboveReady = false
      inc n
    if lanes > 0:
      while lanes < 32: lane(spare, spare, 0)
      wave(work, w, (kinds and 8) != 0, (kinds and 16) != 0)
    for i in 0 ..< lateCount:
      let k = int(late[i])
      lateRow(line(k) +! 1, dst +! (k * w), w)
    writeFull(dst, n * w)
    copyVec(above, dst +! ((n - 1) * w), w)
    y += n
