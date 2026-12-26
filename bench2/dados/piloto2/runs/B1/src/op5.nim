## Op 5: distancia Manhattan ao zero mais proximo, saturada em 255.
## Por banda de 32 linhas: horizontal no dominio transposto, depois vertical para
## baixo. A vertical para cima roda em blocos com 256 linhas de antevisao, num
## anel de linhas na arena.
import simd, transpose, bufio, arena

proc op5*(W, H: int) =
  let S = (W + 31) and not 31                 # stride das linhas
  let a = arena()
  let tr = cast[int](a)                       # banda transposta: S vetores
  let anel = tr + 32 * S
  let N = ((TamArena - 32 * S) div S) and not 31  # linhas no anel (multiplo de 32)
  template P(p: int): pointer = cast[pointer](p)
  template linha(y: int): int = anel + ((y) mod N) * S
  let um = mm256_set1_epi8(1)
  let cheio = mm256_set1_epi8(-1)
  let zero = mm256_setzero_si256()
  var feitas = 0   # linhas com f calculado (multiplo de 32 ate o fim)
  var saidas = 0   # linhas ja escritas (multiplo de 32)
  while saidas < H:
    while feitas < H and feitas - saidas + 32 <= N:
      let n = min(32, H - feitas)
      let base = linha(feitas)                # banda nunca cruza o fim do anel
      if not readRows(cast[ptr UncheckedArray[uint8]](base), S, W, n): quit(0)
      var x = 0
      var c = cheio
      # transpoe e varre para a direita (bloco a bloco)
      while x < W:
        transpose32(P(base + x), S, P(tr + x * 32), 32)
        var p = tr + x * 32
        let fim = tr + min(x + 32, W) * 32
        template frente(q: int) =
          c = mm256_andnot_si256(mm256_cmpeq_epi8(mm256_loadu_si256(P(q)), zero),
                                 mm256_adds_epu8(c, um))
          mm256_storeu_si256(P(q), c)
        while p + 96 < fim:
          frente(p)
          frente(p + 32)
          frente(p + 64)
          frente(p + 96)
          p += 128
        while p < fim:
          frente(p)
          p += 32
        x += 32
      # varre para a esquerda
      c = cheio
      template volta(q: int) =
        c = mm256_min_epu8(mm256_adds_epu8(c, um), mm256_loadu_si256(P(q)))
        mm256_storeu_si256(P(q), c)
      var p = tr + (W - 1) * 32
      while (p - tr) mod 128 != 96 and p >= tr:
        volta(p)
        p -= 32
      while p >= tr:
        volta(p)
        volta(p - 32)
        volta(p - 64)
        volta(p - 96)
        p -= 128
      x = 0
      while x < W:
        transpose32(P(tr + x * 32), 32, P(base + x), S)
        x += 32
      # vertical para baixo, faixas de 128 bytes (32 quando sobrar)
      let ant = if feitas == 0: 0 else: linha(feitas - 1)
      x = 0
      template desce(c: untyped, q: int) =
        c = mm256_min_epu8(mm256_adds_epu8(c, um), mm256_loadu_si256(P(q)))
        mm256_storeu_si256(P(q), c)
      template inicio(c: untyped, d: int) =
        var c {.noinit.}: M256i
        if ant == 0: c = cheio
        else: c = mm256_loadu_si256(P(ant + x + d))
      while x + 96 < W:
        inicio(c0, 0)
        inicio(c1, 32)
        inicio(c2, 64)
        inicio(c3, 96)
        var q = base + x
        template quatro(q: int) =
          desce(c0, q)
          desce(c1, q + 32)
          desce(c2, q + 64)
          desce(c3, q + 96)
        for i in 0 ..< n shr 1:
          quatro(q)
          quatro(q + S)
          q += 2 * S
        if (n and 1) != 0: quatro(q)
        x += 128
      while x < W:
        inicio(c0, 0)
        var q = base + x
        for i in 0 ..< n:
          desce(c0, q)
          q += S
        x += 32
      feitas += n

    # vertical para cima: [limite, feitas) e so antevisao (nao altera f)
    let limite = if feitas >= H: H else: feitas - 256
    # linhas [saidas, limite) em ate dois trechos contiguos do anel
    var x = 0
    template sobe(largura: static[int]) =
      var c0 = cheio
      var c1 = cheio
      var c2 = cheio
      var c3 = cheio
      template ve(c: untyped, q: int) =
        c = mm256_min_epu8(mm256_adds_epu8(c, um), mm256_loadu_si256(P(q)))
      var y = feitas
      while y > limite:          # antevisao
        dec y
        let q = linha(y) + x
        ve(c0, q)
        when largura == 4:
          ve(c1, q + 32)
          ve(c2, q + 64)
          ve(c3, q + 96)
      while y > saidas:
        # trecho contiguo que termina em y-1
        let k = min(y - saidas, (y - 1) mod N + 1)
        var q = linha(y - 1) + x
        template grava(q: int) =
          ve(c0, q)
          mm256_storeu_si256(P(q), c0)
          when largura == 4:
            ve(c1, q + 32)
            mm256_storeu_si256(P(q + 32), c1)
            ve(c2, q + 64)
            mm256_storeu_si256(P(q + 64), c2)
            ve(c3, q + 96)
            mm256_storeu_si256(P(q + 96), c3)
        for i in 0 ..< k shr 1:
          grava(q)
          grava(q - S)
          q -= 2 * S
        if (k and 1) != 0: grava(q)
        y -= k
    while x + 96 < W:
      sobe(4)
      x += 128
    while x < W:
      sobe(1)
      x += 32
    while saidas < limite:
      let k = min(limite - saidas, N - saidas mod N)
      writeRows(cast[ptr UncheckedArray[uint8]](linha(saidas)), S, W, k)
      saidas += k
