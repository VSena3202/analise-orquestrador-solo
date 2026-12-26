## Operação 2: média da janela (2r+1)x(2r+1) recortada, empate para cima:
## saída = piso((2S + n) / 2n), com S a soma e n a contagem de pixels presentes.
##
## Passo 1: de cada linha que entra, somas móveis W[2k][x] = W[k][x] + W[k][x-k]
## em 16 bits, até largura 16.
## Passo 2: H[x], soma de 2r+1 colunas da linha. Para r < 7 é a soma de poucos W;
## para os demais, H[x+16] = H[x] + W16[x+r+16] - W16[x-r]. Um anel guarda o H das
## linhas da janela, e a que entra ocupa a vaga da que sai: a variação da soma S
## entre linhas é G = H(entra) - H(sai).
##
## Linhas interiores (n constante na vertical) não guardam S, e sim o par (q, R)
## com S + n/2 = q*n + R e -n <= R < n. A nova estimativa de quociente pode errar
## em até uma unidade; o sinal de R corrige exatamente a saída. Linhas em que a
## contagem muda usam S em float: S + 0,25 < 2^22 é exato em 24 bits, e o quarto
## resolve os empates para cima sem alcançar nenhum outro limiar.
import simd, sysio, saida

{.push raises: [].}

type
  Precisao = enum
    Direta        ## G+R sempre cabe em 16 bits (r <= 46)
    Saturada      ## estimativa com soma saturada (r <= 56)
    Metade        ## estimativa com (G+R)/2 (r >= 57)
  Palavras = ptr UncheckedArray[int16]
  Reais = ptr UncheckedArray[float32]

const
  Lote = 8                     # linhas lidas por vez
  # Vetores de linha em posições fixas, para endereçar tudo por poucas bases.
  Marg = 128                   # bytes zerados antes de cada vetor W
  Nivel = Marg + 2 * (2048 + 63 + 81)
  Tw = 2 * (2048 + 64)         # vetor de 16 bits por coluna
  Resto = 0
  Cont = Tw
  Inv = 2 * Tw
  Soma = 3 * Tw                # float
  Largura = 5 * Tw             # float
  Quoc = 7 * Tw                # byte
  Estado = 7 * Tw + 2048 + 64

func niveis(m: int): int =
  ## Maior largura móvel (log2) usada com o raio m; zero indica r >= 7.
  case m
  of 1: 0
  of 2: 1
  of 3: 2
  of 4, 5, 6: 3
  else: 4

proc somas(linha: P, t0: P, e: int, k: static int) =
  ## Somas móveis de uma linha nas colunas 0 ..< e. Com k = 4 só W16 interessa e
  ## W4 sai direto dos bytes: cada SAD contra zero soma as quatro colunas
  ## terminadas em cada posição.
  var p = linha
  var t = t0
  let z = zero()
  template sobe(v: var V, x: int, j: static int) =
    when j < k:
      v = addw(v, ld(t +! (2 * x + j * Nivel - (2 shl j))))
      st(t +! (2 * x + (j + 1) * Nivel), v)
  template duplo(x: int) =
    block:
      when k == 4:
        let a = sad4(ld(p +! (x - 3)), z, 0)     # colunas x..x+7 e x+16..x+23
        let b = sad4(ld(p +! (x + 5)), z, 0)     # colunas x+8..x+15 e x+24..x+31
        var v0 = perm2(a, b, 0x20)
        var v1 = perm2(a, b, 0x31)
        st(t +! (2 * x + 2 * Nivel), v0)
        st(t +! (2 * x + 32 + 2 * Nivel), v1)
      else:
        var v0 = zx(p +! x)
        var v1 = zx(p +! (x + 16))
        st(t +! 2 * x, v0)
        st(t +! (2 * x + 32), v1)
        sobe(v0, x, 0); sobe(v1, x + 16, 0)
        sobe(v0, x, 1); sobe(v1, x + 16, 1)
      sobe(v0, x, 2); sobe(v1, x + 16, 2)
      sobe(v0, x, 3); sobe(v1, x + 16, 3)
  let fim = linha +! e
  while p <% fim +! -224:
    duplo(0); duplo(32); duplo(64); duplo(96)
    duplo(128); duplo(160); duplo(192); duplo(224)
    p = p +! 256
    t = t +! 512
  while p <% fim:
    duplo(0)
    p = p +! 32
    t = t +! 64

template movel(t: P, x: int, j, fim: static int): V =
  ## Soma de 2^j colunas terminada em x + fim.
  ld(t +! (2 * x + j * Nivel + 2 * fim))

template percorre(t0: P, r: int, m: static int, w: int, n, anda, corpo: untyped) =
  ## Executa corpo(x, H0, H1) para cada bloco de 32 colunas, com x constante em
  ## relação às bases, e anda() a cada n colunas. m: raio, se menor que 7; zero
  ## para a recorrência de passo 16; -1 para H nulo (nenhuma linha entra).
  var ent {.inject.} = t0
  when m == 0:
    ent = t0 +! (4 * Nivel + 2 * r)
    var sai = t0 +! (4 * Nivel - 2 * r - 2)
    var g = zero()
    block:
      var x = -((r + 15) and not 15)
      while x < 0:
        g = addw(g, ld(ent +! 2 * x))
        x += 16
  template janela(x: int): V =
    when m == 0:
      g = subw(addw(g, ld(ent +! 2 * x)), ld(sai +! 2 * x))
      g
    elif m < 0: zero()
    elif m == 1: addw(addw(movel(ent, x, 0, 1), movel(ent, x, 0, 0)), movel(ent, x, 0, -1))
    elif m == 2: addw(addw(movel(ent, x, 1, 2), movel(ent, x, 1, 0)), movel(ent, x, 0, -2))
    elif m == 3: addw(addw(movel(ent, x, 2, 3), movel(ent, x, 1, -1)), movel(ent, x, 0, -3))
    elif m == 4: addw(movel(ent, x, 3, 4), movel(ent, x, 0, -4))
    elif m == 5: addw(addw(movel(ent, x, 3, 5), movel(ent, x, 1, -3)), movel(ent, x, 0, -5))
    else: addw(addw(movel(ent, x, 3, 6), movel(ent, x, 2, -2)), movel(ent, x, 0, -6))
  template passo(xx: int) =
    let g0 = janela(xx)
    let g1 = janela(xx + 16)
    corpo(xx, g0, g1)
  template avanca(c: int) =
    ent = ent +! 2 * c
    when m == 0: sai = sai +! 2 * c
    anda(c)
  let fim = ent +! 2 * w
  when n == 256:
    while ent <% fim +! -448:
      passo(0); passo(32); passo(64); passo(96)
      passo(128); passo(160); passo(192); passo(224)
      avanca(256)
  while ent <% fim +! -64:
    passo(0); passo(32)
    avanca(64)
  if ent <% fim: passo(0)

template quociente(pr, g, e, x, meio, dq, rn: untyped) =
  ## dq: variação do quociente; rn: novo resto, já gravado.
  let soma = addw(g, ld(e +! (2 * (x) + Resto)))
  let est = when pr == Direta: soma
            elif pr == Saturada: addsw(g, ld(e +! (2 * (x) + Resto)))
            else: avguw(g xor meio, ld(e +! (2 * (x) + Resto))) xor meio
  let dq = mulhrsw(est, ld(e +! (2 * (x) + Inv)))
  let rn = subw(soma, mullw(dq, ld(e +! (2 * (x) + Cont))))
  st(e +! (2 * (x) + Resto), rn)

proc guarda(t, vaga: P, r, w: int, m: static int) =
  ## Apenas põe no anel o H de uma linha que entra na primeira janela.
  var v = vaga
  template corpo(x: int, h0, h1: V) =
    st(v +! 2 * x, h0)
    st(v +! (2 * x + 32), h1)
  template anda(c: int) = v = v +! 2 * c
  percorre(t, r, m, w, 64, anda, corpo)

proc interior(t, estado, vaga, dst: P, r, w: int, m: static int, pr: static Precisao) =
  let z = zero()
  when pr == Metade:
    let meio = wset(0x8000)
  var e = estado
  var qs = estado +! Quoc
  var d = dst
  var v = vaga
  template corpo(x: int, h0, h1: V) =
    let g0 = subw(h0, ld(v +! 2 * x))
    let g1 = subw(h1, ld(v +! (2 * x + 32)))
    quociente(pr, g0, e, x, meio, a0, r0)
    quociente(pr, g1, e, x + 16, meio, a1, r1)
    let q = addb(packsw(a0, a1), ld(qs +! x))
    st(qs +! x, q)
    let neg = gtb(z, packsw(r0, r1))
    let o = when pr == Metade: subb(q, neg) else: addb(q, neg)
    st(d +! x, permq(o, 0xD8))
    st(v +! 2 * x, h0)                       # H toma a vaga da linha que sai
    st(v +! (2 * x + 32), h1)
  template anda(c: int) =
    e = e +! 2 * c
    qs = qs +! c
    d = d +! c
    v = v +! 2 * c
  percorre(t, r, m, w, 256, anda, corpo)

proc borda(t, estado, vaga, dst: P, r, w, ny: int, m: static int) =
  let fy = set1f(cfloat(ny))
  let ordem = setr(0, 4, 1, 5, 2, 6, 3, 7)
  var e = estado
  var d = dst
  var v = vaga
  template parte(g: V, o: int): V =
    let s = addf(cvt(g), ldf(e +! (o + Soma)))
    stf(e +! (o + Soma), s)
    rnd(divf(s, mulf(fy, ldf(e +! (o + Largura)))))
  template corpo(x: int, h0, h1: V) =
    let g0 = subw(h0, ld(v +! 2 * x))
    let g1 = subw(h1, ld(v +! (2 * x + 32)))
    let p0 = parte(sxwd(lo128(g0)), 4 * x)
    let p1 = parte(sxwd(hi128(g0, 1)), 4 * x + 32)
    let p2 = parte(sxwd(lo128(g1)), 4 * x + 64)
    let p3 = parte(sxwd(hi128(g1, 1)), 4 * x + 96)
    st(d +! x, permd(packusw(packusd(p0, p1), packusd(p2, p3)), ordem))
    st(v +! 2 * x, h0)
    st(v +! (2 * x + 32), h1)
  template anda(c: int) =
    e = e +! 4 * c
    d = d +! c
    v = v +! 2 * c
  percorre(t, r, m, w, 64, anda, corpo)

proc contagem(x, r, w: int): int {.inline.} = min(x, r) + min(w - 1 - x, r) + 1

proc inicia(e, colunas: P, r, w: int) =
  ## Soma da primeira linha a partir das somas de coluna em 16 bits.
  let c = cast[Palavras](colunas)
  let s = cast[Reais](e +! Soma)
  let l = cast[Reais](e +! Largura)
  var acc = 0'i32
  for x in 0 ..< min(r, w): acc += c[x]
  let a = min(r + 1, w)
  let b = max(a, w - r)
  template termo(x: int, entra, sai: bool) =
    if entra: acc += c[x + r]
    if sai: acc -= c[x - r - 1]
    s[x] = float32(acc) + 0.25'f32
  for x in 0 ..< a: termo(x, x + r < w, false)
  for x in a ..< b: termo(x, true, true)
  for x in b ..< w: termo(x, false, x > r)
  for x in 0 ..< a: l[x] = float32(contagem(x, r, w))
  for x in b ..< w: l[x] = float32(contagem(x, r, w))
  let cheio = set1f(cfloat(contagem(a, r, w)))
  var x = a
  while x < b - 7:
    stf(addr l[x], cheio)
    x += 8
  while x < b:
    l[x] = float32(contagem(x, r, w))
    inc x

proc trocaMetades(q: P, w: int) =
  var x = 0
  while x < w:
    st(q +! x, permq(ld(q +! x), 0xD8))
    x += 32

proc paraResto(e, feita: P, r, w: int, pr: Precisao) =
  ## Converte S na forma (q, R), usando a linha de saída recém-calculada.
  let s = cast[Reais](e +! Soma)
  let resto = cast[Palavras](e +! Resto)
  let cont = cast[Palavras](e +! Cont)
  let inv = cast[Palavras](e +! Inv)
  let q = e +! Quoc
  let win = 2 * r + 1
  let dobro = if pr == Metade: 2 else: 1
  let c0 = win * win
  block:
    let vc = wset(c0)
    let vi = wset((65536 * dobro div c0 + 1) shr 1)
    var x = 0
    while x < w:
      st(addr cont[x], vc)
      st(addr inv[x], vi)
      x += 16
    for i in 0 ..< r:
      let c = (r + 1 + i) * win
      let v = int16((65536 * dobro div c + 1) shr 1)
      cont[i] = int16(c)
      inv[i] = v
      cont[w - 1 - i] = int16(c)
      inv[w - 1 - i] = v
  let vies = if pr == Metade: 0x8000'u16 else: 0'u16
  let desc = if pr == Metade: 1'u16 else: 0'u16
  for x in 0 ..< w:
    # q arredondado: S = q*n + R com -n/2 <= R <= n/2; o estado usa R + n/2,
    # recentrado somando um a q quando R passa da metade.
    let n = cast[uint16](cont[x])
    let v = uint16(int32(s[x]) and 0xFFFF) + (n shr 1) - uint16(feita[x]) * n
    let sobe = if v >= ((n + 1) shr 1): 1'u16 else: 0'u16
    resto[x] = cast[int16]((v - sobe * n) xor vies)
    q[x] = uint8((uint16(feita[x]) + sobe - desc) and 255)
  trocaMetades(q, w)

proc paraSoma(e: P, w: int, pr: Precisao) =
  let s = cast[Reais](e +! Soma)
  let resto = cast[Palavras](e +! Resto)
  let cont = cast[Palavras](e +! Cont)
  let q = e +! Quoc
  trocaMetades(q, w)
  let vies = if pr == Metade: 0x8000'u16 else: 0'u16
  let desc = if pr == Metade: 1'u16 else: 0'u16
  for x in 0 ..< w:
    let n = int32(cont[x])
    let k = int32(cast[int16](cast[uint16](resto[x]) xor vies))
    let neg = k shr 31                           # -1 se R < 0
    let v = int32((uint16(q[x]) + desc + cast[uint16](cast[int16](neg))) and 255)
    s[x] = float32(v * n + k + (n and neg) - (n shr 1)) + 0.25'f32

proc suavizacao*(w, h, r: int) =
  if r == 0:
    copia(w, h)
    return
  let win = 2 * r + 1
  let s = w + r + 96                    # margem direita sempre zero
  let na = min(h, win)                  # linhas no anel de H
  let sa = 2 * w + 64
  let total = Marg + Lote * s + (na + 1) * sa + Marg + 5 * Nivel + Estado + saidaBytes(w)
  let base = allocZ(total)
  let bruto = base +! Marg              # linhas lidas, ainda não usadas
  let anel = bruto +! Lote * s
  let nula = anel +! na * sa            # vaga vazia
  let t = nula +! (sa + Marg)
  let estado = nula +! (sa + Marg + 5 * Nivel - Marg)
  let pr = if r <= 46: Direta elif r <= 56: Saturada else: Metade
  var o: Saida
  o.init(estado +! Estado, w)

  var lidas = 0
  template entrada(y: int): P =
    ## Linha y da imagem; as linhas são pedidas em ordem.
    if y == lidas:
      let c = min(Lote, h - lidas)
      readRows(bruto, s, w, c)
      lidas += c
    bruto +! (y and (Lote - 1)) * s
  template vaga(y: int): P = anel +! (y mod na) * sa

  template porRaio(f: untyped) =
    case r
    of 1: f(1)
    of 2: f(2)
    of 3: f(3)
    of 4: f(4)
    of 5: f(5)
    of 6: f(6)
    else: f(0)

  # Primeira janela: somas de coluna em 16 bits e H de cada linha.
  let colunas = estado +! Resto
  for y in 0 .. min(r, h - 1):
    let p = entrada(y)
    var x = 0
    while x < w:
      st(colunas +! 2 * x, addw(zx(p +! x), ld(colunas +! 2 * x)))
      x += 16
    template f(m: static int) =
      somas(p, t, w + r, niveis(m))
      guarda(t, vaga(y), r, w, m)
    porRaio(f)
  inicia(estado, colunas, r, w)

  var feita: P = nil
  template faixaDeBorda(ini, fim: int) =
    ## Linhas em que a janela perde linhas em cima ou embaixo.
    for y in ini ..< fim:
      let ny = min(y + r, h - 1) - max(y - r, 0) + 1
      feita = o.row(w)
      if y > 0 and y + r < h:
        let p = entrada(y + r)
        template f(m: static int) =
          somas(p, t, w + r, niveis(m))
          borda(t, estado, vaga(y + r), feita, r, w, ny, m)
        porRaio(f)
      else:
        let v = if y > r: vaga(y - r - 1) else: nula
        borda(t, estado, v, feita, r, w, ny, -1)

  let a = r + 1
  let b = h - r
  if w >= win and a < b:
    faixaDeBorda(0, a)
    paraResto(estado, feita, r, w, pr)
    var v = anel
    template miolo(m: static int, pr: static Precisao) =
      for y in a ..< b:
        let p = entrada(y + r)
        somas(p, t, w + r, niveis(m))
        interior(t, estado, v, o.row(w), r, w, m, pr)
        v = v +! sa
        if v == nula: v = anel
    template f(m: static int) =
      when m > 0: miolo(m, Direta)
      else:
        case pr
        of Direta: miolo(m, Direta)
        of Saturada: miolo(m, Saturada)
        of Metade: miolo(m, Metade)
    porRaio(f)
    paraSoma(estado, w, pr)
    faixaDeBorda(b, h)
  else: faixaDeBorda(0, h)
  o.flush()
  release(base, total)
