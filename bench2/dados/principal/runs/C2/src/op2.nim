## Operação 2: média da janela quadrada recortada, empates para cima.
##
## 1. Soma horizontal H (u16) de cada linha: para r <= 7 compondo somas de quatro
##    pixels; acima disso por diferença de prefixos módulo 2^16, com colunas
##    pares e ímpares em vetores separados.
## 2. Soma vertical corrente: S(z) = S(z-1) + H(z) - H(z-L), com anel de H.
## 3. Divisão exata por n = colunas × linhas presentes:
##    * r <= 7: S cabe em u16 e a divisão é multiplicação alta e deslocamento;
##    * r >= 8: S vive nos bits baixos da mantissa de um float32, e uma única
##      operação produz o quociente já arredondado como inteiro (subnormal, cujos
##      bits são o próprio valor). O recíproco é ligeiramente maior que 1/n:
##      255·δ < 1/(2n) impede erro, δ > 0 leva o empate para cima.
import simd, rowio, division

# Os núcleos avançam cada ponteiro base em vez de usar índice comum: assim os
# deslocamentos entre linhas ficam na própria instrução, sem somas à parte.
{.localPassC: "-fno-ivopts".}

const
  PixPad = 64
  PixStride = PixPad + 2048 + 128      # zeros dos dois lados
  RowsIn = 8
  SumLen = 2 * (1024 + 96)             # prefixo de uma paridade
  SumStride = 2 * SumLen
  OutRows = RowsIn
  OutStride = 2048 + 32
  TabStride = 6 * 256                  # tabela das colunas de borda, por linha
  Group = 4                            # linhas por passada vertical

type
  Mode = enum
    None      ## só acumula
    Main      ## janela completa: constantes únicas
    Flat      ## janela completa na horizontal: constantes por linha
    Table     ## constantes por linha e coluna
  Ctx = object
    pix: int                 # primeira linha de pixels do lote
    a, b, c, d: int          # prefixos: H(par)=a-b, H(ímpar)=c-d (r >= 8)
    quad: int                # somas de 4 pixels, r <= 7
    hNew, hOld, hs: int      # anel de H e seu passo
    acc: int                 # S por bloco
    outp: int
    tab: int                 # endereço da tabela para a coluna 0
    m1, m2: V                # constantes de Main
    sh1: X
    flat: array[Group * 3, V]

var ctx {.noinit, align: 32.}: Ctx

# Variável para o GCC não decompor o produto (ver pairSum na operação 1).
var wordPairSum: int32

proc prefixRows(pix, e0, n: int) =
  ## Quatro linhas. e[k] = soma dos 2k primeiros pixels; o[k] = e[k] + pixel 2k
  ## (mod 2^16), com o = e + SumLen.
  let ones = set8(1)
  let mul = set32(wordPairSum)       # [w0, w1] -> [w0, w0+w1]
  const Z = 128'u8
  let
    dup2 = rep16([Z, Z, Z, Z, 2, 3, 2, 3, Z, Z, Z, Z, 10, 11, 10, 11])
    dup4 = rep16([Z, Z, Z, Z, Z, Z, Z, Z, 6, 7, 6, 7, 6, 7, 6, 7])
    dup8 = rep16([14'u8, 15, 14, 15, 14, 15, 14, 15, 14, 15, 14, 15, 14, 15, 14, 15])
  var c0 = zeroV()
  var c1 = c0
  var c2 = c0
  var c3 = c0
  var p = pix
  var e = e0
  while p < pix + n:
    template row(j: int; carry: V) =
      let v = ld(p + j * PixStride)
      var t = mullo32(maddubs(v, ones), mul)
      t = add16(t, shuf8(t, dup2))
      t = add16(t, shuf8(t, dup4))
      let q = shuf8(t, dup8)
      t = add16(add16(t, perm128(q, q, 0x08)), carry)
      st(e + j * SumStride + 2, t)
      st(e + j * SumStride + SumLen, sub16(t, srli16(v, 8)))
      carry = set16(cast[cshort](p16(e + j * SumStride + 32)))
    row(0, c0)
    row(1, c1)
    row(2, c2)
    row(3, c3)
    p += 32
    e += 32

template hEven(j: int): V =
  ## Somas horizontais das colunas pares, linha j do lote.
  sub16(ld(pa + j * SumStride), ld(pb + j * SumStride))

template hOdd(j: int): V =
  sub16(ld(pc + j * SumStride), ld(pd + j * SumStride))

template quads(p: int): V =
  ## Somas u16 de 4 pixels consecutivos a partir de p, p+1 ... p+15.
  mpsad(perm64(ld(p), 0x94), none, 0)

const Newest = [0, 0, 0, 0, 0, 2, 2, 4]   # âncora mais à direita, por raio

template hDirect(rad: static int; j, o: int): V =
  ## Soma de 2·rad+1 pixels para as 16 colunas a partir de o, compondo somas de
  ## 4 (as já calculadas ficam em quad) e um pixel somado ou descontado.
  let px = pix + j * PixStride + o
  let sq = quad + j * SumStride + 2 * o
  when rad == 1: sub16(quads(px - 1), widen8(ldx(px + 2)))
  elif rad == 2: add16(quads(px - 2), widen8(ldx(px + 2)))
  else:
    let f = quads(px + Newest[rad])
    st(sq + 2 * Newest[rad], f)
    when rad == 3: sub16(add16(f, ld(sq - 6)), widen8(ldx(px + 0)))
    elif rad == 4: add16(add16(f, ld(sq - 8)), widen8(ldx(px + 4)))
    elif rad == 5: sub16(add16(add16(f, ld(sq - 10)), ld(sq - 2)), widen8(ldx(px + 2)))
    elif rad == 6: add16(add16(add16(f, ld(sq - 12)), ld(sq - 4)), widen8(ldx(px + 6)))
    else: sub16(add16(add16(add16(f, ld(sq - 14)), ld(sq - 6)), ld(sq + 2)), widen8(ldx(px + 4)))

proc small[rad: static int, mode: static Mode](b0, b1: int) {.noinline.} =
  ## Blocos de 32 colunas [b0, b1), quatro linhas; S em u16 (r <= 7).
  ## As faixas de uma linha devem ser visitadas da esquerda para a direita.
  var
    pix = ctx.pix + b0
    quad = ctx.quad + 2 * b0
    acc = ctx.acc + 2 * b0
    outp = ctx.outp + b0
    tab = ctx.tab + 6 * b0
    hn = ctx.hNew + 2 * b0
    ho = ctx.hOld + 2 * b0
  let
    s = ctx.hs
    s3 = 3 * s
    none = zeroV()
    m1 = ctx.m1
    sh1 = ctx.sh1
    last = ctx.outp + b1
  when rad >= 3:
    if b0 == 0:
      for j in 0 ..< Group:
        st(quad + j * SumStride + 2 * Newest[rad] - 32,
           quads(pix + j * PixStride + Newest[rad] - 16))
  while outp < last:
    var sa = ld(acc)
    var sb = ld(acc + 32)
    template k(j, i: int): V =
      when mode == Flat: ctx.flat[3 * j + i mod 3]
      else: ld(tab + j * TabStride + 32 * i)
    template row(j, off: int) =
      let na = hDirect(rad, j, 0)
      let nb = hDirect(rad, j, 16)
      sa = add16(sa, sub16(na, ld(ho + off)))
      sb = add16(sb, sub16(nb, ld(ho + off + 32)))
      st(hn + off, na)
      st(hn + off + 32, nb)
      when mode == Main:
        let qa = srl16(mulhu16(sa, m1), sh1)
        let qb = srl16(mulhu16(sb, m1), sh1)
      else:
        let qa = mulhu16(mulhu16(add16(sa, k(j, 0)), k(j, 1)), k(j, 2))
        let qb = mulhu16(mulhu16(add16(sb, k(j, 3)), k(j, 4)), k(j, 5))
      st(outp + j * OutStride, perm64(packus16(qa, qb), 0xD8))
    row(0, 0)
    row(1, s)
    row(2, 2 * s)
    row(3, s3)
    st(acc, sa)
    st(acc + 32, sb)
    hn += 64
    ho += 64
    pix += 32
    quad += 64
    acc += 64
    outp += 32
    when mode == Table: tab += 192

proc large[mode: static Mode](b0, b1: int) {.noinline.} =
  ## Idem para S de até 22 bits. Cada bloco usa quatro vetores de 8 somas:
  ## colunas 4j, 4j+1, 4j+2 e 4j+3.
  var
    pa = ctx.a + b0
    pb = ctx.b + b0
    pc = ctx.c + b0
    pd = ctx.d + b0
    acc = ctx.acc + 4 * b0
    outp = ctx.outp + b0
    tab = ctx.tab + 4 * b0
  let
    s = ctx.hs
    s3 = 3 * s
    evenW = set32(1)
    m1 = toF(ctx.m1)
    m2 = toF(ctx.m2)
    order = rep16([0'u8, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15])
  var hn = ctx.hNew + 2 * b0
  var ho = ctx.hOld + 2 * b0
  let last = ctx.outp + b1
  while outp < last:
    var s0 = ld(acc)
    var s1 = ld(acc + 32)
    var s2 = ld(acc + 64)
    var sb = ld(acc + 96)
    template advance(j, off: int) =
      let ne = hEven(j)
      let no = hOdd(j)
      let de = sub16(ne, ld(ho + off))
      let dd = sub16(no, ld(ho + off + 32))
      st(hn + off, ne)
      st(hn + off + 32, no)
      s0 = add32(s0, maddwd(de, evenW))
      s1 = add32(s1, maddwd(dd, evenW))
      s2 = add32(s2, srai32(de, 16))
      sb = add32(sb, srai32(dd, 16))
    template quo(j: int; v: V; i: int): V =
      when mode == Main: toI(fmadd(toF(v), m1, m2))
      elif mode == Flat: toI(mulF(subF(toF(v), m2), toF(ctx.flat[j])))
      else: toI(mulF(subF(toF(v), m2), toF(ld(tab + j * TabStride + 32 * i))))
    template emit(j: int; q0, q1, q2, q3: V) =
      when mode != None:
        let lohi = packs32(quo(j, q0, 0), quo(j, q1, 1))
        let hihi = packs32(quo(j, q2, 2), quo(j, q3, 3))
        st(outp + j * OutStride, shuf8(packus16(lohi, hihi), order))
    template next(j, off: int) =
      # Avança antes de dividir a linha anterior: o fmadd pode destruir a soma.
      let q0 = s0
      let q1 = s1
      let q2 = s2
      let q3 = sb
      advance(j, off)
      emit(j - 1, q0, q1, q2, q3)
    advance(0, 0)
    next(1, s)
    next(2, 2 * s)
    next(3, s3)
    st(acc, s0)
    st(acc + 32, s1)
    st(acc + 64, s2)
    st(acc + 96, sb)
    emit(3, s0, s1, s2, sb)
    hn += 64
    ho += 64
    pa += 32
    pb += 32
    pc += 32
    pd += 32
    outp += 32
    acc += 128
    when mode == Table: tab += 128

proc blur*(W, H, r: int) =
  wordPairSum = 0x00010001
  let
    L = 2 * r + 1
    small16 = r <= 7 and W >= 3 and H >= 3
    # Múltiplo do lote. As primeiras fendas têm cópia no fim (escrita antes),
    # para que quatro linhas antigas seguidas nunca deem a volta.
    ringRows = max(32, (L + 2 * Group - 1) and not (Group - 1))
    blocksW = (W + 31) and not 31
    hs = 2 * blocksW
    ring = buffer((ringRows + Group) * hs)
    # rascunho
    acc = scratch()
    tab = acc + 4 * 2048
    sums = tab + Group * TabStride
    dst = sums + Group * SumStride
    pix0 = dst + OutRows * OutStride + PixPad
    zero = zeroV()
  # Folgas: zeros dos dois lados dos pixels e antes dos prefixos.
  for i in 0 ..< RowsIn:
    let p = pix0 + i * PixStride
    fill(p - PixPad, PixPad, zero)
    fill(p + W, 128, zero)
  fill(sums, Group * SumStride, zero)
  # Linhas que "saem" da janela antes de existirem valem zero.
  for z in 0 ..< min(L, H + r + Group):
    let k = (z - L + ringRows) mod ringRows
    fill(ring + k * hs, hs, zero)
    if k < Group: fill(ring + (k + ringRows) * hs, hs, zero)

  let nMain = L * L
  var mainBias = 0
  var hasMain = true
  if small16:
    var mul, sh = 0
    hasMain = magic(nMain, mul, sh, mainBias)
    ctx.m1 = set16(cast[cshort](uint16(mul)))
    ctx.sh1 = cnt(cint(sh))
    fill(acc, 2 * blocksW, set16(cshort(mainBias)))
  else:
    var rec, k, start: uint32
    hasMain = fused(nMain, rec, k, start)
    if not hasMain: start = Bias
    ctx.m1 = set32(cast[cint](rec))
    ctx.m2 = set32(cast[cint](k))
    mainBias = int(start)
    fill(acc, 4 * blocksW, set32(cast[cint](start)))
  let mainM2 = ctx.m2
  let baseV = set32(cast[cint](uint32(mainBias)))

  # Blocos com todas as colunas a distância >= r das bordas laterais.
  var in0 = (r + 31) and not 31
  var in1 = (W - r) and not 31
  if W - r <= 0 or in1 <= in0:
    in0 = blocksW
    in1 = blocksW
  let bytes = if small16: 6 else: 4    # por coluna na tabela
  let tabRight = tab - bytes * (in1 - in0)

  # 1/colunas para cada coluna de borda, já na ordem das lanes.
  var inv {.noinit, align: 32.}: array[256, float]
  var cols {.noinit.}: array[256, uint8]
  let edgeCols = in0 + (blocksW - in1)
  for i in 0 ..< edgeCols:
    let x = min(W - 1, if i < in0: i else: i - in0 + in1)
    let n = min(x + r, W - 1) - max(x - r, 0) + 1
    cols[i] = uint8(n)
    inv[(i and not 31) + 8 * (i and 3) + ((i and 31) shr 2)] = RecNudge / float(n)

  proc fillTable(t, rows, edgeCols, mainBias: int; small16: bool;
                 inv: ptr array[256, float]; cols: ptr array[256, uint8]) =
    if small16:
      var lastN, mul, sh, bias = 0
      for i in 0 ..< edgeCols:
        let n = int(cols[i]) * rows
        if n != lastN:
          discard magic(n, mul, sh, bias)
          lastN = n
        let o = t + 6 * (i and not 31) + 96 * ((i and 31) shr 4) + (i and 15) * 2
        p16(o) = cast[uint16](int16(bias - mainBias))
        p16(o + 32) = uint16(mul)
        p16(o + 64) = uint16(1 shl (16 - sh))
    else:
      # 2^-74 e 1/linhas entram num só fator.
      let c = 1.0 / float(rows) / 18889465931478580854784.0
      let f = cast[ptr array[256, float32]](t)
      for i in 0 ..< edgeCols: f[i] = float32(inv[i] * c)

  var tabRows: array[Group, int]
  var tabInner = false
  proc setFlat(j, n, mainBias: int; small16: bool) =
    if small16:
      var mul, sh, bias = 0
      discard magic(n, mul, sh, bias)
      ctx.flat[3 * j] = set16(cshort(bias - mainBias))
      ctx.flat[3 * j + 1] = set16(cast[cshort](uint16(mul)))
      ctx.flat[3 * j + 2] = set16(cast[cshort](uint16(1 shl (16 - sh))))
    else: ctx.flat[j] = set32(cast[cint](recip(n)))

  template kernel(mode: static Mode; b0, b1: int) =
    if b0 >= b1: discard
    elif small16:
      const m = if mode == None: Flat else: mode
      case r
      of 1: small[1, m](b0, b1)
      of 2: small[2, m](b0, b1)
      of 3: small[3, m](b0, b1)
      of 4: small[4, m](b0, b1)
      of 5: small[5, m](b0, b1)
      of 6: small[6, m](b0, b1)
      else: small[7, m](b0, b1)
    else: large[mode](b0, b1)

  # Endereços dos prefixos: H(x) = P(x+r+1) - P(x-r).
  let h = r div 2
  let e0 = sums + 96
  let o0 = e0 + SumLen
  if (r and 1) == 1:
    ctx.a = e0 + 2 * (h + 1)
    ctx.b = o0 - 2 * (h + 1)
    ctx.c = o0 + 2 * (h + 1)
    ctx.d = e0 - 2 * h
  else:
    ctx.a = o0 + 2 * h
    ctx.b = e0 - 2 * h
    ctx.c = e0 + 2 * (h + 1)
    ctx.d = o0 - 2 * h
  ctx.quad = sums + 64
  ctx.hs = hs
  ctx.acc = acc

  var pending = 0                      # linhas prontas em dst
  var z = 0
  while z < H + r:
    let q = z and (RowsIn - 1)
    if z < H:
      let m = min(RowsIn, H - z)
      if q == 0: readRows(pix0, PixStride, W, m)
      for j in max(0, H - z) ..< Group: fill(pix0 + (q + j) * PixStride, W, zero)
      ctx.pix = pix0 + q * PixStride
      if not small16: prefixRows(ctx.pix, e0, W + r + 2)
    elif z < H + Group:
      # Daqui em diante só saem linhas.
      for j in 0 ..< Group: fill(pix0 + j * PixStride, W, zero)
      ctx.pix = pix0
      fill(sums, Group * SumStride, zero)
    let wrap = z mod ringRows == 0
    ctx.hNew = ring + (if wrap: ringRows else: z mod ringRows) * hs
    ctx.hOld = ring + ((z - L + 4 * ringRows) mod ringRows) * hs
    ctx.outp = dst + pending * OutStride
    if z + Group <= r: kernel(None, 0, blocksW)
    else:
      # No miolo da imagem todas as janelas têm L linhas e nada muda de valor.
      let inner = z >= 2 * r and z + Group <= H
      let full = inner and hasMain
      var rows {.noinit.}: array[Group, int]
      if not (inner and tabInner):
        for j in 0 ..< Group:
          let y = z + j - r
          rows[j] = if y >= 0 and y < H: min(z + j, H - 1) - max(y - r, 0) + 1 else: 1
          if tabRows[j] != rows[j]:
            fillTable(tab + j * TabStride, rows[j], edgeCols, mainBias, small16, addr inv, addr cols)
            tabRows[j] = rows[j]
        tabInner = inner
      ctx.m2 = baseV
      ctx.tab = tab
      kernel(Table, 0, in0)
      if in0 < in1:
        if full:
          ctx.m2 = mainM2
          kernel(Main, in0, in1)
        else:
          for j in 0 ..< Group: setFlat(j, L * rows[j], mainBias, small16)
          kernel(Flat, in0, in1)
      ctx.m2 = baseV
      ctx.tab = tabRight
      kernel(Table, in1, blocksW)
      pending += Group
      let y1 = z + Group - r           # primeira linha ainda não calculada
      if pending == OutRows or y1 >= H:
        let last = min(y1, H)
        let first = max(0, y1 - pending)
        writeRows(dst + (first - (y1 - pending)) * OutStride, OutStride, W, last - first)
        pending = 0
    if wrap:
      for i in 0 ..< Group * hs div 32:
        st(ring + 32 * i, ld(ring + ringRows * hs + 32 * i))
    z += Group
