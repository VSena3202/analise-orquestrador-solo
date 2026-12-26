## Op 1: reconstrucao de linhas estilo PNG (bpp=1) por wavefront em bandas de 32.
## No passo t o elemento i do vetor processa a coluna t-i da linha i.
import simd, transpose, bufio, arena

const Iota = block:
  var a: array[32, uint8]
  for i in 0 ..< 32: a[i] = uint8(i)
  a
let iota = Iota

proc op1*(W, H: int) =
  let passo = (W + 128 + 31) and not 31       # stride da saida (com folgas)
  let a = arena()
  let ent = a                                 # 32*(W+1) + folga
  let tEnt = cast[ptr UncheckedArray[uint8]](addr a[70_000])  # residuos transpostos (1 KiB)
  let tSai = cast[ptr UncheckedArray[uint8]](addr a[71_040])  # resultados transpostos (1 KiB)
  let sai = cast[int](addr a[72_128]) + 32    # linha 0, coluna 0
  let topo = sai + 31 * passo                 # ultima linha da banda anterior
  zeroMem(cast[pointer](topo - 32), passo)
  let blocos = (W + 31 + 31) shr 5
  var y = 0
  while y < H:
    let n = min(32, H - y)
    if not readExact(ent, n * (W + 1)): quit(0)
    var tipos {.noinit.}: array[32, uint8]
    for i in 0 ..< 32:
      tipos[i] = if i < n: a[i * (W + 1)] else: 0'u8
    let ft = mm256_loadu_si256(addr tipos)
    let e4 = mm256_cmpeq_epi8(ft, mm256_set1_epi8(4))
    let usaA = mm256_or_si256(e4, mm256_cmpeq_epi8(ft, mm256_set1_epi8(1)))
    let usaB = mm256_or_si256(e4, mm256_cmpeq_epi8(ft, mm256_set1_epi8(2)))
    let media = mm256_cmpeq_epi8(ft, mm256_set1_epi8(3))
    let um = mm256_set1_epi8(1)
    var res = mm256_setzero_si256()           # resultado do passo anterior
    var cima = mm256_setzero_si256()          # B do passo anterior (= C atual)
    var t0 = 0

    template um_passo(k: int, mascarar: static[bool]) =
      block:
        let x = mm256_inserti128_si256(
          mm256_castsi128_si256(mm_loadu_si128(cast[pointer](topo + t0 + k - 15))),
          mm256_castsi256_si128(res), 1)
        let vb = mm256_alignr_epi8(res, x, 15)
        let ma = mm256_and_si256(res, usaA)
        let mb = mm256_and_si256(vb, usaB)
        let mc = mm256_and_si256(cima, e4)
        let dBp = mm256_subs_epu8(mb, mc)
        let dBn = mm256_subs_epu8(mc, mb)
        let dAp = mm256_subs_epu8(ma, mc)
        let dAn = mm256_subs_epu8(mc, ma)
        let pa = mm256_or_si256(dBp, dBn)
        let pb = mm256_or_si256(dAp, dAn)
        let m = mm256_min_epu8(pa, pb)
        let ab = mm256_blendv_epi8(mb, ma, mm256_cmpeq_epi8(m, pa))
        let opostos = mm256_max_epu8(mm256_min_epu8(dBp, dAn), mm256_min_epu8(dBn, dAp))
        let dif = mm256_sub_epi8(mm256_max_epu8(pa, pb), m)
        let naoC = mm256_cmpeq_epi8(mm256_max_epu8(opostos, dif), dif)  # opostos <= dif
        let paeth = mm256_blendv_epi8(mc, ab, naoC)
        let med = mm256_sub_epi8(mm256_avg_epu8(res, vb),
                                 mm256_and_si256(mm256_xor_si256(res, vb), um))
        let pred = mm256_blendv_epi8(paeth, med, media)
        var v = mm256_add_epi8(pred, mm256_loadu_si256(addr tEnt[k * 32]))
        when mascarar:   # colunas negativas (t < i) ficam em zero
          v = mm256_and_si256(v, mm256_cmpgt_epi8(
            mm256_set1_epi8(int8(k + 1)), mm256_loadu_si256(unsafeAddr iota)))
        res = v
        cima = vb
        mm256_storeu_si256(addr tSai[k * 32], v)

    for bloco in 0 ..< blocos:
      t0 = bloco * 32
      # linha i da entrada: ent + i*(W+1) + 1 + t - i  =>  stride W
      transpose32(addr ent[1 + t0], W, tEnt, 32)
      if bloco == 0:
        for k in 0 ..< 32: um_passo(k, true)
      else:
        var k = 0
        while k < 32:
          um_passo(k, false)
          um_passo(k + 1, false)
          um_passo(k + 2, false)
          um_passo(k + 3, false)
          k += 4
      transpose32(tSai, 32, cast[pointer](sai + t0), passo - 1)
    writeRows(cast[ptr UncheckedArray[uint8]](sai), passo, W, n)
    y += n
