## Ligações mínimas para os intrínsecos AVX2 do próprio GCC e aritmética de ponteiros.
{.passC: "-mavx2 -fno-stack-protector".}

{.push header: "<immintrin.h>", noSideEffect.}
type
  M256i* {.importc: "__m256i", bycopy.} = object
  M256* {.importc: "__m256", bycopy.} = object
  M128i* {.importc: "__m128i", bycopy.} = object

proc load*(p: pointer): M256i {.importc: "_mm256_loadu_si256".}
proc store*(p: pointer, a: M256i) {.importc: "_mm256_storeu_si256".}
proc load128*(p: pointer): M128i {.importc: "_mm_loadu_si128".}
proc store128*(p: pointer, a: M128i) {.importc: "_mm_storeu_si128".}
proc low128*(a: M256i): M128i {.importc: "_mm256_castsi256_si128".}
proc extract128*(a: M256i, i: cint): M128i {.importc: "_mm256_extracti128_si256".}
proc zero*(): M256i {.importc: "_mm256_setzero_si256".}
proc set8*(a: uint8): M256i {.importc: "_mm256_set1_epi8".}
proc set16*(a: uint16): M256i {.importc: "_mm256_set1_epi16".}
proc bcast128*(a: M128i): M256i {.importc: "_mm256_broadcastsi128_si256".}
proc cvtsi128*(a: cint): M128i {.importc: "_mm_cvtsi32_si128".}
proc add8*(a, b: M256i): M256i {.importc: "_mm256_add_epi8".}
proc sub8*(a, b: M256i): M256i {.importc: "_mm256_sub_epi8".}
proc adds8*(a, b: M256i): M256i {.importc: "_mm256_adds_epu8".}
proc subs8*(a, b: M256i): M256i {.importc: "_mm256_subs_epu8".}
proc min8*(a, b: M256i): M256i {.importc: "_mm256_min_epu8".}
proc max8*(a, b: M256i): M256i {.importc: "_mm256_max_epu8".}
proc avg8*(a, b: M256i): M256i {.importc: "_mm256_avg_epu8".}
proc cmpeq8*(a, b: M256i): M256i {.importc: "_mm256_cmpeq_epi8".}
proc movemask8*(a: M256i): cint {.importc: "_mm256_movemask_epi8".}
proc add16*(a, b: M256i): M256i {.importc: "_mm256_add_epi16".}
proc sub16*(a, b: M256i): M256i {.importc: "_mm256_sub_epi16".}
proc abs16*(a: M256i): M256i {.importc: "_mm256_abs_epi16".}
proc max16*(a, b: M256i): M256i {.importc: "_mm256_max_epi16".}
proc avg16*(a, b: M256i): M256i {.importc: "_mm256_avg_epu16".}
proc mullo16*(a, b: M256i): M256i {.importc: "_mm256_mullo_epi16".}
proc mulhi16*(a, b: M256i): M256i {.importc: "_mm256_mulhi_epu16".}
proc cmpgt16*(a, b: M256i): M256i {.importc: "_mm256_cmpgt_epi16".}
proc srl16*(a: M256i, n: M128i): M256i {.importc: "_mm256_srl_epi16".}
proc srli16*(a: M256i, n: cint): M256i {.importc: "_mm256_srli_epi16".}
proc maddubs*(a, b: M256i): M256i {.importc: "_mm256_maddubs_epi16".}
proc mpsad*(a, b: M256i, i: cint): M256i {.importc: "_mm256_mpsadbw_epu8".}
proc packus16*(a, b: M256i): M256i {.importc: "_mm256_packus_epi16".}
proc packus32*(a, b: M256i): M256i {.importc: "_mm256_packus_epi32".}
proc zx8to16*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi16".}
proc zx16to32*(a: M128i): M256i {.importc: "_mm256_cvtepu16_epi32".}
proc cvtps*(a: M256i): M256 {.importc: "_mm256_cvtepi32_ps".}
proc cvttps*(a: M256): M256i {.importc: "_mm256_cvttps_epi32".}
proc divps*(a, b: M256): M256 {.importc: "_mm256_div_ps".}
proc set1ps*(a: cfloat): M256 {.importc: "_mm256_set1_ps".}
proc `and`*(a, b: M256i): M256i {.importc: "_mm256_and_si256".}
proc `or`*(a, b: M256i): M256i {.importc: "_mm256_or_si256".}
proc `xor`*(a, b: M256i): M256i {.importc: "_mm256_xor_si256".}
proc andnot*(a, b: M256i): M256i {.importc: "_mm256_andnot_si256".}
proc blendv8*(a, b, m: M256i): M256i {.importc: "_mm256_blendv_epi8".}
proc shuf8*(a, m: M256i): M256i {.importc: "_mm256_shuffle_epi8".}
proc perm64*(a: M256i, i: cint): M256i {.importc: "_mm256_permute4x64_epi64".}
proc perm128*(a, b: M256i, i: cint): M256i {.importc: "_mm256_permute2x128_si256".}
proc alignr8*(a, b: M256i, i: cint): M256i {.importc: "_mm256_alignr_epi8".}
proc set32*(a: int32): M256i {.importc: "_mm256_set1_epi32".}
proc add32*(a, b: M256i): M256i {.importc: "_mm256_add_epi32".}
proc sub32*(a, b: M256i): M256i {.importc: "_mm256_sub_epi32".}
proc mullo32*(a, b: M256i): M256i {.importc: "_mm256_mullo_epi32".}
proc srli32*(a: M256i, n: cint): M256i {.importc: "_mm256_srli_epi32".}
proc slliBytes*(a: M256i, i: cint): M256i {.importc: "_mm256_slli_si256".}
proc lo8*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi8".}
proc hi8*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi8".}
proc lo16*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi16".}
proc hi16*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi16".}
proc lo32*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi32".}
proc hi32*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi32".}
proc lo64*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi64".}
proc hi64*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi64".}
proc gather32raw(base: ptr cint, idx: M256i, scale: cint): M256i {.importc: "_mm256_i32gather_epi32".}
{.pop.}

type
  Bytes* = ptr UncheckedArray[uint8]
  Words* = ptr UncheckedArray[uint16]

template `+!`*(p: Bytes, i: int): Bytes = cast[Bytes](cast[int](p) + (i))
template `+!`*(p: Words, i: int): Words = cast[Words](cast[int](p) + 2 * (i))
template gather32*(base: Bytes, idx: M256i): M256i = gather32raw(cast[ptr cint](base), idx, 1)
template roundUp*(x, a: int): int = (x + a - 1) and not (a - 1)

proc fill*(p: pointer, n: int, v: M256i) {.inline.} =
  ## Preenche em blocos de 32 bytes; pode ultrapassar n em até 31 bytes.
  var i = 0
  while i < n:
    store(cast[Bytes](p) +! i, v)
    i += 32

let transposeTab = [0'u8, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15]

proc transposeIdx*(): M256i =
  ## Máscara de shuffle que transpõe 4x4 bytes em cada metade de 128 bits.
  bcast128(load128(unsafeAddr transposeTab))

template gather4Cols*(base: Bytes, idx: array[4, M256i], shuf: M256i,
                      c0, c1, c2, c3: M256i) =
  ## Lê 4 colunas de 32 linhas; byte i de cK é a coluna K da linha i.
  let
    g0 = shuf8(gather32(base, idx[0]), shuf)
    g1 = shuf8(gather32(base, idx[1]), shuf)
    g2 = shuf8(gather32(base, idx[2]), shuf)
    g3 = shuf8(gather32(base, idx[3]), shuf)
    u0 = lo32(g0, g1)
    u1 = lo32(g2, g3)
    u2 = hi32(g0, g1)
    u3 = hi32(g2, g3)
  c0 = lo64(u0, u1)
  c1 = hi64(u0, u1)
  c2 = lo64(u2, u3)
  c3 = hi64(u2, u3)

proc gatherIndex*(offs: array[32, int32]): array[4, M256i] {.inline, noinit.} =
  ## Agrupa os deslocamentos das 32 linhas na ordem exigida por gather4Cols.
  var t {.noinit.}: array[32, int32]
  for j in 0 ..< 4:
    for k in 0 ..< 4:
      t[8 * j + k] = offs[4 * j + k]
      t[8 * j + 4 + k] = offs[16 + 4 * j + k]
  for j in 0 ..< 4: result[j] = load(addr t[8 * j])

template transpose16x32*(s: array[16, M256i], outRow: untyped) =
  ## s[c] tem a coluna c de 32 linhas; chama outRow(k, v) com v = linha k | linha 16+k.
  var a {.noinit.}, b {.noinit.}: array[16, M256i]
  template stage(src, dst, l, h: untyped) =
    # Rede perfeita: quatro rodadas de intercalação (i, i+8) equivalem à transposição.
    dst[0] = l(src[0], src[8]); dst[1] = h(src[0], src[8])
    dst[2] = l(src[1], src[9]); dst[3] = h(src[1], src[9])
    dst[4] = l(src[2], src[10]); dst[5] = h(src[2], src[10])
    dst[6] = l(src[3], src[11]); dst[7] = h(src[3], src[11])
    dst[8] = l(src[4], src[12]); dst[9] = h(src[4], src[12])
    dst[10] = l(src[5], src[13]); dst[11] = h(src[5], src[13])
    dst[12] = l(src[6], src[14]); dst[13] = h(src[6], src[14])
    dst[14] = l(src[7], src[15]); dst[15] = h(src[7], src[15])
  stage(s, a, lo8, hi8)
  stage(a, b, lo8, hi8)
  stage(b, a, lo8, hi8)
  stage(a, b, lo8, hi8)
  outRow(0, b[0]); outRow(1, b[1]); outRow(2, b[2]); outRow(3, b[3])
  outRow(4, b[4]); outRow(5, b[5]); outRow(6, b[6]); outRow(7, b[7])
  outRow(8, b[8]); outRow(9, b[9]); outRow(10, b[10]); outRow(11, b[11])
  outRow(12, b[12]); outRow(13, b[13]); outRow(14, b[14]); outRow(15, b[15])
