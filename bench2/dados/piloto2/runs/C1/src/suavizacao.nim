## Operação 2. Somas horizontais por prefixo módulo 2^16, somas verticais
## deslizantes e divisão exata por recíproco. Empates arredondam para cima.
##
## As amostras ficam em fases: colunas pares e ímpares (16 bits) e, nas somas de
## 32 bits, as quatro classes de x mod 4. Isso dispensa alargar e reordenar.
import simd, bufio

const
  Pref = 2 * (1024 + 128)                     # bytes por vetor de prefixos
var
  prefixos: array[2 * Pref, uint8]            # pares, depois ímpares
  larg {.align(64), noinit.}: array[MaxLado, int32]
  soma {.align(64), noinit.}: array[MaxLado, int32]
  recip {.align(64), noinit.}: array[MaxLado, int32]
  # variante de 16 bits (área máxima <= 255)
  vies {.align(64), noinit.}: array[MaxLado, uint16]
  mult {.align(64), noinit.}: array[MaxLado, uint16]
  desl {.align(64), noinit.}: array[MaxLado, uint16]
  tabMult, tabDesl, tabVies {.noinit.}: array[256, uint16]
  ordem4, ordemTopo {.align(32).}: array[32, uint8]

template pPar: int = cast[int](addr prefixos[128])
template pImp: int = cast[int](addr prefixos[Pref + 128])
template ender(a: untyped): int = cast[int](addr a[0])

proc prefixar(p, w, r: int) =
  ## P(x) = soma dos pixels 0..x mod 2^16; P(x) = 0 antes da linha e
  ## P(x) = P(w-1) depois dela.
  let uns = set8(1)
  let topo = load(ender ordemTopo)
  var vai = zero()
  let e = pPar
  let o = pImp
  var x = 0
  while x < w:
    let v = load(p + x)
    var s = maddubs(v, uns)
    s = add16(s, bsll(s, 2))
    s = add16(s, bsll(s, 4))
    s = add16(s, bsll(s, 8))
    s = add16(s, shuf8(perm128(s, s, 0x08), topo))
    s = add16(s, vai)
    vai = shuf8(perm64(s, 0xFF), topo)
    store(o + x, s)
    store(e + x, sub16(s, srl16(v, 8)))
    x += 32
  let ultimo = if (w and 1) == 0: int(u16(o + w - 2)) else: int(u16(e + w - 1))
  let u = set16(ultimo)
  let fe = e + ((w + 1) and not 1)
  let fo = o + (w and not 1)
  x = 0
  while x <= r + 1:
    store(fe + x, u)
    store(fo + x, u)
    x += 32

type Janela = object
  ma, mb, ia, ib: int      # endereços: P(mais) e P(menos) para pares e ímpares

proc janela(r: int): Janela =
  let m = r shr 1
  if (r and 1) == 0:
    Janela(ma: pPar + 2*m, mb: pImp - 2*m - 2, ia: pImp + 2*m, ib: pPar - 2*m)
  else:
    Janela(ma: pImp + 2*m, mb: pPar - 2*m - 2, ia: pPar + 2*m + 2, ib: pImp - 2*m - 2)

proc passo[Novo, Velho, Grava, Curto: static bool](
    j: Janela, anel, dst, w: int) =
  ## Entra uma linha na janela vertical, sai a que ocupava o mesmo lugar do anel.
  let
    baixa = set32(1)
    ordem = load(ender ordem4)
    s = ender soma
    c = ender recip
    c1 = ender mult
    c2 = ender desl
    (ma, mb, ia, ib) = (j.ma, j.mb, j.ia, j.ib)
  var x = 0
  while x < w:
    var de, dm {.noinit.}: V
    when Novo:
      let he = sub16(load(ma + x), load(mb + x))
      let hm = sub16(load(ia + x), load(ib + x))
      when Velho:
        de = sub16(he, load(anel + 2*x))
        dm = sub16(hm, load(anel + 2*x + 32))
      else:
        de = he
        dm = hm
      store(anel + 2*x, he)
      store(anel + 2*x + 32, hm)
    else:
      de = sub16(zero(), load(anel + 2*x))
      dm = sub16(zero(), load(anel + 2*x + 32))
    when Curto:
      let se = add16(de, load(s + 2*x))
      let sm = add16(dm, load(s + 2*x + 32))
      store(s + 2*x, se)
      store(s + 2*x + 32, sm)
      when Grava:
        let qe = mulhi16(mulhi16(se, load(c1 + 2*x)), load(c2 + 2*x))
        let qm = mulhi16(mulhi16(sm, load(c1 + 2*x + 32)), load(c2 + 2*x + 32))
        store(dst + x, qe or sll16(qm, 8))
    else:
      let s0 = add32(madd16(de, baixa), load(s + 4*x))
      let s1 = add32(madd16(dm, baixa), load(s + 4*x + 32))
      let s2 = add32(sra32(de, 16), load(s + 4*x + 64))
      let s3 = add32(sra32(dm, 16), load(s + 4*x + 96))
      store(s + 4*x, s0)
      store(s + 4*x + 32, s1)
      store(s + 4*x + 64, s2)
      store(s + 4*x + 96, s3)
      when Grava:
        let q0 = toI(toF(s0) * loadF(c + 4*x))
        let q1 = toI(toF(s1) * loadF(c + 4*x + 32))
        let q2 = toI(toF(s2) * loadF(c + 4*x + 64))
        let q3 = toI(toF(s3) * loadF(c + 4*x + 96))
        store(dst + x, shuf8(packus16(packs32(q0, q1), packs32(q2, q3)), ordem))
    x += 32

template largura(x, w, r: int): int =
  (if x < w: min(x + r, w - 1) - max(x - r, 0) + 1 else: 1)

template reciproco(area: V): V =
  ## Menor float estritamente acima do 1/area arredondado: o quociente
  ## truncado fica exato para somas < 2^23 e areas <= 127^2.
  add32(asI(set1f / toF(area)), set32(1))

proc areaLonga(w, r, h, hAnt: int) =
  ## Atualiza viés (area div 2, embutido na soma) e recíprocos quando a altura
  ## recortada da janela muda.
  let vh = set32(h)
  let va = set32(hAnt)
  let set1f = toF(set32(1))
  let s = ender soma
  let c = ender recip
  let l = ender larg
  let cheia = 2*r + 1
  let intIni = (r + 31) and not 31            # blocos inteiramente internos
  let intFim = (w - r) and not 31
  let area = set32(cheia * h)
  let rInt = reciproco(area)
  let dInt = set32((cheia * h) div 2 - (cheia * hAnt) div 2)
  var x = 0
  while x < w:
    if x >= intIni and x < intFim:
      unroll(k, 4):
        store(s + 4*x + 32*k, add32(dInt, load(s + 4*x + 32*k)))
        store(c + 4*x + 32*k, rInt)
    else:
      unroll(k, 4):
        let lv = load(l + 4*x + 32*k)
        let a = mul32(lv, vh)
        let dv = sub32(srl32(a, 1), srl32(mul32(lv, va), 1))
        store(s + 4*x + 32*k, add32(dv, load(s + 4*x + 32*k)))
        store(c + 4*x + 32*k, reciproco(a))
    x += 32

proc prepararTabelas(maxArea: int) =
  ## floor(n/A) = ((n*M) >> 16) >> s para todo n de 16 bits; quando M por
  ## excesso não basta, usa-se M por falta com n+1 (embutido no viés).
  for a in 2 .. maxArea:
    var s = 0
    while (2 shl s) <= a: inc s
    var mais = 0
    var m = 0
    if a == 2:
      m = 65535
      mais = 1
    elif (a and (a - 1)) == 0:
      m = 32768
      dec s
    else:
      let t = 65536 shl s
      m = (t + a - 1) div a
      if m * a - t > (1 shl s):
        dec m
        mais = 1
    tabMult[a] = uint16(m)
    tabDesl[a] = uint16(65536 shr s)
    tabVies[a] = uint16(a div 2 + mais)

proc areaCurta(w, r, h: int) =
  let s = ender soma
  let intIni = (r + 31) and not 31
  let intFim = (w - r) and not 31
  var x = 0
  while x < w:
    if x >= intIni and x < intFim:
      let a = (2*r + 1) * h
      let b = set16(int(tabVies[a]))
      let dv = sub16(b, load(ender(vies) + 2*x))
      let m1 = set16(int(tabMult[a]))
      let m2 = set16(int(tabDesl[a]))
      unroll(k, 2):
        store(s + 2*x + 32*k, add16(dv, load(s + 2*x + 32*k)))
        store(ender(vies) + 2*x + 32*k, b)
        store(ender(mult) + 2*x + 32*k, m1)
        store(ender(desl) + 2*x + 32*k, m2)
    else:
      for i in x ..< x + 32:
        let a = int(larg[i]) * h
        let b = tabVies[a]
        u16(s + 2*i) = u16(s + 2*i) + b - vies[i]
        vies[i] = b
        mult[i] = tabMult[a]
        desl[i] = tabDesl[a]
    x += 32

proc laco[Curto: static bool](w, h, r: int) =
  let
    j = janela(r)
    cheia = 2*r + 1
    passoAnel = 2 * ((w + 31) and not 31)
  let lado = (w + 31) and not 31
  for x in 0 ..< lado:
    let v = int32(largura(x, w, r))
    # índice da coluna x na disposição em fases
    when Curto:
      larg[(x and not 31) + ((x and 1) shl 4) + ((x and 31) shr 1)] = v
    else:
      larg[(x and not 31) + ((x and 3) shl 3) + ((x and 31) shr 2)] = v
  block:
    let n = lado * (if Curto: 2 else: 4)
    var i = 0
    while i < n:
      store(ender(soma) + i, zero())
      i += 32
    when Curto:
      i = 0
      while i < n:
        store(ender(vies) + i, zero())
        i += 32
  var
    vaga = 0
    hAnt = 0
  for k in 0 ..< h + r:                       # k: linha que entra; sai y = k - r
    let anel = rascunho + vaga * passoAnel
    inc vaga
    if vaga == cheia: vaga = 0
    let y = k - r
    if k < h: prefixar(consumir(w), w, r)
    if y < 0:
      if k < h: passo[true, false, false, Curto](j, anel, 0, w)
      continue
    let alt = min(k, h - 1) - max(y - r, 0) + 1
    if alt != hAnt:
      when Curto: areaCurta(w, r, alt)
      else: areaLonga(w, r, alt, hAnt)
      hAnt = alt
    let dst = reservar(w)
    if k < h:
      if k >= cheia: passo[true, true, true, Curto](j, anel, dst, w)
      else: passo[true, false, true, Curto](j, anel, dst, w)
    elif k >= cheia:
      passo[false, true, true, Curto](j, anel, dst, w)
    else:                                     # nada entra nem sai: linha nula
      var i = 0
      while i < passoAnel:
        store(anel + i, zero())
        i += 32
      passo[false, true, true, Curto](j, anel, dst, w)

proc suavizar*(w, h, r: int) =
  if r == 0 or (w == 1 and h == 1):
    for y in 0 ..< h:
      let p = consumir(w)
      copiar(reservar(w), p, w)
    return
  for i in 0 ..< 32:
    ordem4[i] = uint8(((i and 3) shl 2) or ((i and 15) shr 2))
    ordemTopo[i] = uint8(14 + (i and 1))
  let maxArea = min(2*r + 1, w) * min(2*r + 1, h)
  if maxArea <= 255:
    prepararTabelas(maxArea)
    laco[true](w, h, r)
  else:
    laco[false](w, h, r)
