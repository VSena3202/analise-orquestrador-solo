## Camada fina sobre os intrínsecos AVX2/FMA do compilador C.
## Endereços são representados por `int` para manter a aritmética explícita.

{.passC: "-mavx2 -mfma".}

{.push header: "<immintrin.h>".}
type
  V* {.importc: "__m256i", bycopy.} = object
  F* {.importc: "__m256", bycopy.} = object
  X* {.importc: "__m128i", bycopy.} = object

proc loaduRaw(p: pointer): V {.importc: "_mm256_loadu_si256", nodecl.}
proc storeuRaw(p: pointer, v: V) {.importc: "_mm256_storeu_si256", nodecl.}
proc loadupsRaw(p: ptr cfloat): F {.importc: "_mm256_loadu_ps", nodecl.}
proc storeupsRaw(p: ptr cfloat, v: F) {.importc: "_mm256_storeu_ps", nodecl.}
proc storeu128Raw(p: pointer, v: X) {.importc: "_mm_storeu_si128", nodecl.}
proc low128*(v: V): X {.importc: "_mm256_castsi256_si128", nodecl.}
proc zero*(): V {.importc: "_mm256_setzero_si256", nodecl.}
proc set8*(b: cchar): V {.importc: "_mm256_set1_epi8", nodecl.}
proc set16*(b: cshort): V {.importc: "_mm256_set1_epi16", nodecl.}
proc set32*(b: cint): V {.importc: "_mm256_set1_epi32", nodecl.}
proc setr32*(a, b, c, d, e, f, g, h: cint): V {.importc: "_mm256_setr_epi32", nodecl.}
proc setr64*(a, b, c, d: clonglong): V {.importc: "_mm256_setr_epi64x", nodecl.}
proc add8*(a, b: V): V {.importc: "_mm256_add_epi8", nodecl.}
proc add16*(a, b: V): V {.importc: "_mm256_add_epi16", nodecl.}
proc add32*(a, b: V): V {.importc: "_mm256_add_epi32", nodecl.}
proc sub16*(a, b: V): V {.importc: "_mm256_sub_epi16", nodecl.}
proc sub8*(a, b: V): V {.importc: "_mm256_sub_epi8", nodecl.}
proc addsu8*(a, b: V): V {.importc: "_mm256_adds_epu8", nodecl.}
proc subsu8*(a, b: V): V {.importc: "_mm256_subs_epu8", nodecl.}
proc minu8*(a, b: V): V {.importc: "_mm256_min_epu8", nodecl.}
proc maxu8*(a, b: V): V {.importc: "_mm256_max_epu8", nodecl.}
proc max16*(a, b: V): V {.importc: "_mm256_max_epi16", nodecl.}
proc abs16*(a: V): V {.importc: "_mm256_abs_epi16", nodecl.}
proc avgu8*(a, b: V): V {.importc: "_mm256_avg_epu8", nodecl.}
proc eq8*(a, b: V): V {.importc: "_mm256_cmpeq_epi8", nodecl.}
proc `and`*(a, b: V): V {.importc: "_mm256_and_si256", nodecl.}
proc `or`*(a, b: V): V {.importc: "_mm256_or_si256", nodecl.}
proc andnot*(a, b: V): V {.importc: "_mm256_andnot_si256", nodecl.}
proc blendv*(a, b, m: V): V {.importc: "_mm256_blendv_epi8", nodecl.}
proc shuf8*(a, m: V): V {.importc: "_mm256_shuffle_epi8", nodecl.}
proc perm2*(a, b: V, i: cint): V {.importc: "_mm256_permute2x128_si256", nodecl.}
proc alignr*(a, b: V, i: cint): V {.importc: "_mm256_alignr_epi8", nodecl.}
proc unlo8*(a, b: V): V {.importc: "_mm256_unpacklo_epi8", nodecl.}
proc unhi8*(a, b: V): V {.importc: "_mm256_unpackhi_epi8", nodecl.}
proc unlo32*(a, b: V): V {.importc: "_mm256_unpacklo_epi32", nodecl.}
proc unhi32*(a, b: V): V {.importc: "_mm256_unpackhi_epi32", nodecl.}
proc unlo64*(a, b: V): V {.importc: "_mm256_unpacklo_epi64", nodecl.}
proc unhi64*(a, b: V): V {.importc: "_mm256_unpackhi_epi64", nodecl.}
proc maddubs*(a, b: V): V {.importc: "_mm256_maddubs_epi16", nodecl.}
proc madd16*(a, b: V): V {.importc: "_mm256_madd_epi16", nodecl.}
proc mullo16*(a, b: V): V {.importc: "_mm256_mullo_epi16", nodecl.}
proc mulhiu16*(a, b: V): V {.importc: "_mm256_mulhi_epu16", nodecl.}
proc sll16*(a: V, i: cint): V {.importc: "_mm256_slli_epi16", nodecl.}
proc srlv16*(a: V, n: X): V {.importc: "_mm256_srl_epi16", nodecl.}
proc sllv16*(a: V, n: X): V {.importc: "_mm256_sll_epi16", nodecl.}
proc sra32*(a: V, i: cint): V {.importc: "_mm256_srai_epi32", nodecl.}
proc packs32*(a, b: V): V {.importc: "_mm256_packs_epi32", nodecl.}
proc packus16*(a, b: V): V {.importc: "_mm256_packus_epi16", nodecl.}
proc gatherRaw(p: ptr cint, idx: V, scale: cint): V {.importc: "_mm256_i32gather_epi32", nodecl.}
proc setf*(x: cfloat): F {.importc: "_mm256_set1_ps", nodecl.}
proc asF*(a: V): F {.importc: "_mm256_castsi256_ps", nodecl.}
proc asV*(a: F): V {.importc: "_mm256_castps_si256", nodecl.}
proc roundF*(a: F): V {.importc: "_mm256_cvtps_epi32", nodecl.}
proc mulf*(a, b: F): F {.importc: "_mm256_mul_ps", nodecl.}
proc subf*(a, b: F): F {.importc: "_mm256_sub_ps", nodecl.}
proc divf*(a, b: F): F {.importc: "_mm256_div_ps", nodecl.}
proc fmadd*(a, b, c: F): F {.importc: "_mm256_fmadd_ps", nodecl.}
{.pop.}

template load*(p: int): V = loaduRaw(cast[pointer](p))
template store*(p: int, v: V) = storeuRaw(cast[pointer](p), v)
template loadF*(p: int): F = loadupsRaw(cast[ptr cfloat](p))
template storeF*(p: int, v: F) = storeupsRaw(cast[ptr cfloat](p), v)
template store128*(p: int, v: V) = storeu128Raw(cast[pointer](p), low128(v))
template gather*(p: int, idx: V): V = gatherRaw(cast[ptr cint](p), idx, 1)
template byteAt*(p: int): untyped = cast[ptr uint8](p)[]
template ones*(): V = set8(cast[cchar](255'u8))

template unroll4*(k, body: untyped) =
  block:
    const k {.inject.} = 0
    body
  block:
    const k {.inject.} = 1
    body
  block:
    const k {.inject.} = 2
    body
  block:
    const k {.inject.} = 3
    body

template unroll8*(k, body: untyped) =
  unroll4(kLow):
    block:
      const k {.inject.} = kLow
      body
  unroll4(kHigh):
    block:
      const k {.inject.} = kHigh + 4
      body

template tshuf*(): V =
  ## Agrupa, em cada faixa de 128 bits, os bytes por coluna módulo 4.
  setr64(0x0D0905010C080400, 0x0F0B07030E0A0602, 0x0D0905010C080400, 0x0F0B07030E0A0602)

template transpose4*(g0, g1, g2, g3, c0, c1, c2, c3: untyped) =
  ## g0..g3 guardam dwords (linha: 4 colunas); c0..c3 recebem as quatro
  ## colunas, cada qual com 32 linhas na ordem dos dwords coletados.
  let
    sh = tshuf()
    s0 = shuf8(g0, sh)
    s1 = shuf8(g1, sh)
    s2 = shuf8(g2, sh)
    s3 = shuf8(g3, sh)
    t0 = unlo32(s0, s1)
    t1 = unhi32(s0, s1)
    t2 = unlo32(s2, s3)
    t3 = unhi32(s2, s3)
    c0 {.inject.} = unlo64(t0, t2)
    c1 {.inject.} = unhi64(t0, t2)
    c2 {.inject.} = unlo64(t1, t3)
    c3 {.inject.} = unhi64(t1, t3)

template stepIndex*(s: int, first = 0): V =
  ## Deslocamentos das linhas 0..3 e 16..19 para passo `s`. Somando 4s, 8s e
  ## 12s ao endereço base obtêm-se as demais, em ordem natural de bytes.
  ## O GCC não dobra deslocamentos no endereço base do gather; quando a posição
  ## varia, `first` permite avançar o índice (uma instrução) em vez das bases.
  setr32(cint(first), cint(first + s), cint(first + 2*s), cint(first + 3*s),
         cint(first + 16*s), cint(first + 17*s), cint(first + 18*s), cint(first + 19*s))
