## Op 3: Sobel 3x3, min(255, |Gx|+|Gy|), bordas replicadas.
## Seja Q_y[x] a soma do bloco 2x2 com canto superior esquerdo em (x, y). Entao
##   s = Q_y[x] - Q_{y-1}[x-1],  d = Q_{y-1}[x] - Q_y[x-1],
##   Gx = s + d,  Gy = s - d,  |Gx|+|Gy| = 2*max(|s|, |d|).
## Q <= 1020 e |s|,|d| <= 1020 cabem em i16; packus satura em 255 e
## adds_epu8(v, v) = min(255, 2v). Q e guardado em dois vetores: colunas pares
## E[i] = Q[2i] e impares O[i] = Q[2i+1].
import simd, bufio, arena

const
  Lote = 32          # linhas por bloco de E/S
  Faixa = 2176       # bytes de cada linha i16 (com folga antes e depois)

let intercala = [0'u8, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15,
                 0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15]

proc op3*(W, H: int) =
  let S = (W + 64) and not 31                 # stride de entrada e saida
  let a = arena()
  let base = cast[int](a)
  let ent = base
  let sai = ent + Lote * S
  let lixo = sai + Lote * S                   # saida das linhas de partida
  let q = lixo + S + 64
  var eAnt = q
  var oAnt = q + Faixa
  var eAtu = q + 2 * Faixa
  var oAtu = q + 3 * Faixa
  let pe = q + 4 * Faixa
  let po = q + 5 * Faixa
  template P(p: int): pointer = cast[pointer](p)
  template U(p: int): ptr UncheckedArray[uint8] = cast[ptr UncheckedArray[uint8]](p)
  let um = mm256_set1_epi8(1)
  let mascara = mm256_loadu_si256(unsafeAddr intercala[0])
  var prim = 0      # primeiro pixel da linha anterior
  var prontas = 0   # linhas no bloco de saida

  template processa(linha: int, destino: int) =
    let row = linha
    let dst = destino
    let p0 = int(U(row)[0])
    cast[ptr int16](oAtu - 2)[] = int16(2 * (prim + p0))
    prim = p0
    var x = 0
    while x < W:
      let ne = mm256_maddubs_epi16(mm256_loadu_si256(P(row + x)), um)
      let no = mm256_maddubs_epi16(mm256_loadu_si256(P(row + x + 1)), um)
      let qe = mm256_add_epi16(ne, mm256_loadu_si256(P(pe + x)))
      let qo = mm256_add_epi16(no, mm256_loadu_si256(P(po + x)))
      mm256_storeu_si256(P(pe + x), ne)
      mm256_storeu_si256(P(po + x), no)
      mm256_storeu_si256(P(eAtu + x), qe)
      mm256_storeu_si256(P(oAtu + x), qo)
      let ea = mm256_loadu_si256(P(eAnt + x))
      let par = mm256_max_epi16(
        mm256_abs_epi16(mm256_sub_epi16(qe, mm256_loadu_si256(P(oAnt + x - 2)))),
        mm256_abs_epi16(mm256_sub_epi16(ea, mm256_loadu_si256(P(oAtu + x - 2)))))
      let impar = mm256_max_epi16(
        mm256_abs_epi16(mm256_sub_epi16(qo, ea)),
        mm256_abs_epi16(mm256_sub_epi16(qe, mm256_loadu_si256(P(oAnt + x)))))
      let v = mm256_packus_epi16(par, impar)
      mm256_storeu_si256(P(dst + x),
                         mm256_shuffle_epi8(mm256_adds_epu8(v, v), mascara))
      x += 32
    swap(eAnt, eAtu)
    swap(oAnt, oAtu)

  template emite(linha: int) =
    processa(linha, sai + prontas * S)
    inc prontas
    if prontas == Lote:
      writeRows(U(sai), S, W, prontas)
      prontas = 0

  var y = 0
  var ultima = 0
  while y < H:
    let n = min(Lote, H - y)
    if not readRows(U(ent), S, W, n): quit(0)
    for i in 0 ..< n:
      let row = ent + i * S
      U(row)[W] = U(row)[W - 1]
      if y + i == 0:
        prim = int(U(row)[0])
        processa(row, lixo)        # carrega P da linha 0
        processa(row, lixo)        # Q_{-1}
      else:
        emite(row)
    ultima = ent + (n - 1) * S
    y += n
  emite(ultima)                    # linha H-1 repetida
  if prontas > 0:
    writeRows(U(sai), S, W, prontas)
