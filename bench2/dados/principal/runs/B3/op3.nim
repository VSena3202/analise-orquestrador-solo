## op 3: Sobel |Gx|+|Gy| saturado, borda replicada.
## T_y(x) = 2*(p_y[x]+p_y[x+1]) ; S_y = T_y + T_{y+1}
## |Gx|+|Gy| = max(|S_y(x)-S_{y-1}(x-1)|, |S_{y-1}(x)-S_y(x-1)|)
## Tiras verticais de 32 colunas: T e S da linha anterior ficam em registradores,
## nas fases x-1 (m), x (z) e x+1 (p). Coluna x par usa (z, m); impar, (p, z).
import es, arena, simd

const
  Passo = 2112  # passo constante de entrada e saida: deslocamentos imediatos
  Margem = 32   # bytes antes da coluna 0 (p[-1] replica p[0])
  Bloco = 112   # linhas de saida por bloco; multiplo de 8

template par(p: Bytes, o: int): M256i =
  mm256_maddubs_epi16(mm256_loadu_si256(p +! o), dois)
template soma(a, b: M256i): M256i = mm256_add_epi16(a, b)
template dif(a, b: M256i): M256i = mm256_sub_epi16(a, b)
template mag(u, v: M256i): M256i =
  mm256_max_epi16(mm256_abs_epi16(u), mm256_abs_epi16(v))

proc tira(q, s: Bytes, linhas: int) {.noinline.} =
  ## q = linha y0-1 da entrada e s = linha y0 da saida, ambos na coluna da tira.
  ## Calcula `linhas` arredondado para multiplo de 8 (o excesso e descartado).
  let
    dois = mm256_set1_epi8(2)
    ordem = mm256_setr_epi8(
      0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15,
      0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15)
  var
    q = q
    s = s
    n = linhas
    tm = par(q, Passo - 1)
    tz = par(q, Passo)
    tp = par(q, Passo + 1)
    sm = soma(par(q, -1), tm)
    sz = soma(par(q, 0), tz)
    sp = soma(par(q, 1), tp)
  template saida(k: int, nm, nz, np, am, az, ap: M256i) =
    # n* = S_y, a* = S_{y-1}; satura em 255 e entrelaca pares/impares
    mm256_storeu_si256(s +! (k * Passo), mm256_shuffle_epi8(mm256_packus_epi16(
      mag(dif(nz, am), dif(az, nm)),
      mag(dif(np, az), dif(ap, nz))), ordem))
  template duas(k: int) =
    block:
      let
        um = par(q, (k + 2) * Passo - 1)
        uz = par(q, (k + 2) * Passo)
        up = par(q, (k + 2) * Passo + 1)
        vm = soma(tm, um)
        vz = soma(tz, uz)
        vp = soma(tp, up)
      saida(k, vm, vz, vp, sm, sz, sp)
      tm = par(q, (k + 3) * Passo - 1)
      tz = par(q, (k + 3) * Passo)
      tp = par(q, (k + 3) * Passo + 1)
      sm = soma(um, tm)
      sz = soma(uz, tz)
      sp = soma(up, tp)
      saida(k + 1, sm, sz, sp, vm, vz, vp)
  while true:
    duas(0)
    duas(2)
    duas(4)
    duas(6)
    q = q +! (8 * Passo)
    s = s +! (8 * Passo)
    n -= 8
    if n <= 0: break

proc contorno*(w, h: int) =
  let
    mem = bytes(reservar(Margem + (Bloco + 2) * Passo + Bloco * Passo))
    ent = mem +! Margem                 # linha i do bloco = y0 - 1 + i
    sai = mem +! (Margem + (Bloco + 2) * Passo)
  template linha(i: int): Bytes = ent +! ((i) * Passo)
  template ler(i, n: int) =
    lerLinhas(linha(i), Passo, w, n)
    for r in i ..< i + n:
      let p = linha(r)
      cast[ptr uint8](p -! 1)[] = p[0]  # replica as bordas laterais
      p[w] = p[w - 1]
  template copiar(de, para: int) =
    copyMem(linha(para) -! 1, linha(de) -! 1, w + 2)
  ler(1, 1)
  copiar(1, 0)                          # y = -1 replica y = 0
  var y0 = 0
  while true:
    let
      n = min(Bloco, h - y0)
      novas = min(n, h - y0 - 1)        # linhas y0+1 .. y0+novas
    ler(2, novas)
    if novas < n: copiar(n, n + 1)      # y = h replica y = h-1
    var x = 0
    while x < w:
      tira(ent +! x, sai +! x, n)
      x += 32
    escreverLinhas(sai, Passo, w, n)
    y0 += n
    if y0 >= h: break
    copiar(n, 0)
    copiar(n + 1, 1)
