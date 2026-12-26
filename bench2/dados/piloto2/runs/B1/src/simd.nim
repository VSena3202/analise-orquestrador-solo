## Bindings AVX2/FMA minimos (importc direto, sem C embutido).
## Imediatos sao `cint` e DEVEM ser literais/constantes no ponto da chamada.
## Declare temporarios com `let` ou `{.noinit.}` para evitar zeragem.
# As demais flags so reduzem instrucoes nos lacos (valem para todos os modulos).
{.passC: "-mavx2 -mfma -fno-ivopts -funroll-loops -fno-tree-pre".}

type
  M256i* {.importc: "__m256i", header: "<immintrin.h>", bycopy.} = object
  M128i* {.importc: "__m128i", header: "<immintrin.h>", bycopy.} = object
  M256* {.importc: "__m256", header: "<immintrin.h>", bycopy.} = object

{.push nodecl, header: "<immintrin.h>".}
proc mm256_loadu_si256*(p: pointer): M256i {.importc: "_mm256_loadu_si256".}
proc mm256_storeu_si256*(p: pointer, a: M256i) {.importc: "_mm256_storeu_si256".}
proc mm256_setzero_si256*(): M256i {.importc: "_mm256_setzero_si256".}
proc mm256_set1_epi8*(x: int8): M256i {.importc: "_mm256_set1_epi8".}
proc mm256_set1_epi16*(x: int16): M256i {.importc: "_mm256_set1_epi16".}
proc mm256_set1_epi32*(x: int32): M256i {.importc: "_mm256_set1_epi32".}
proc mm256_and_si256*(a, b: M256i): M256i {.importc: "_mm256_and_si256".}
proc mm256_or_si256*(a, b: M256i): M256i {.importc: "_mm256_or_si256".}
proc mm256_xor_si256*(a, b: M256i): M256i {.importc: "_mm256_xor_si256".}
proc mm256_andnot_si256*(a, b: M256i): M256i {.importc: "_mm256_andnot_si256".}
proc mm256_add_epi8*(a, b: M256i): M256i {.importc: "_mm256_add_epi8".}
proc mm256_add_epi16*(a, b: M256i): M256i {.importc: "_mm256_add_epi16".}
proc mm256_add_epi32*(a, b: M256i): M256i {.importc: "_mm256_add_epi32".}
proc mm256_sub_epi8*(a, b: M256i): M256i {.importc: "_mm256_sub_epi8".}
proc mm256_sub_epi16*(a, b: M256i): M256i {.importc: "_mm256_sub_epi16".}
proc mm256_sub_epi32*(a, b: M256i): M256i {.importc: "_mm256_sub_epi32".}
proc mm256_adds_epi8*(a, b: M256i): M256i {.importc: "_mm256_adds_epi8".}
proc mm256_adds_epu8*(a, b: M256i): M256i {.importc: "_mm256_adds_epu8".}
proc mm256_adds_epi16*(a, b: M256i): M256i {.importc: "_mm256_adds_epi16".}
proc mm256_adds_epu16*(a, b: M256i): M256i {.importc: "_mm256_adds_epu16".}
proc mm256_subs_epi8*(a, b: M256i): M256i {.importc: "_mm256_subs_epi8".}
proc mm256_subs_epu8*(a, b: M256i): M256i {.importc: "_mm256_subs_epu8".}
proc mm256_subs_epi16*(a, b: M256i): M256i {.importc: "_mm256_subs_epi16".}
proc mm256_subs_epu16*(a, b: M256i): M256i {.importc: "_mm256_subs_epu16".}
proc mm256_min_epu8*(a, b: M256i): M256i {.importc: "_mm256_min_epu8".}
proc mm256_max_epu8*(a, b: M256i): M256i {.importc: "_mm256_max_epu8".}
proc mm256_min_epi16*(a, b: M256i): M256i {.importc: "_mm256_min_epi16".}
proc mm256_max_epi16*(a, b: M256i): M256i {.importc: "_mm256_max_epi16".}
proc mm256_min_epi32*(a, b: M256i): M256i {.importc: "_mm256_min_epi32".}
proc mm256_max_epi32*(a, b: M256i): M256i {.importc: "_mm256_max_epi32".}
proc mm256_avg_epu8*(a, b: M256i): M256i {.importc: "_mm256_avg_epu8".}
proc mm256_cmpeq_epi8*(a, b: M256i): M256i {.importc: "_mm256_cmpeq_epi8".}
proc mm256_cmpeq_epi16*(a, b: M256i): M256i {.importc: "_mm256_cmpeq_epi16".}
proc mm256_cmpeq_epi32*(a, b: M256i): M256i {.importc: "_mm256_cmpeq_epi32".}
proc mm256_cmpgt_epi8*(a, b: M256i): M256i {.importc: "_mm256_cmpgt_epi8".}
proc mm256_cmpgt_epi16*(a, b: M256i): M256i {.importc: "_mm256_cmpgt_epi16".}
proc mm256_cmpgt_epi32*(a, b: M256i): M256i {.importc: "_mm256_cmpgt_epi32".}
proc mm256_abs_epi8*(a: M256i): M256i {.importc: "_mm256_abs_epi8".}
proc mm256_abs_epi16*(a: M256i): M256i {.importc: "_mm256_abs_epi16".}
proc mm256_abs_epi32*(a: M256i): M256i {.importc: "_mm256_abs_epi32".}
proc mm256_unpacklo_epi8*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi8".}
proc mm256_unpackhi_epi8*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi8".}
proc mm256_unpacklo_epi16*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi16".}
proc mm256_unpackhi_epi16*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi16".}
proc mm256_unpacklo_epi32*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi32".}
proc mm256_unpackhi_epi32*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi32".}
proc mm256_unpacklo_epi64*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi64".}
proc mm256_unpackhi_epi64*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi64".}
proc mm256_blendv_epi8*(a, b, mask: M256i): M256i {.importc: "_mm256_blendv_epi8".}
proc mm256_alignr_epi8*(a, b: M256i, n: cint): M256i {.importc: "_mm256_alignr_epi8".}
proc mm256_blend_epi16*(a, b: M256i, n: cint): M256i {.importc: "_mm256_blend_epi16".}
proc mm256_blend_epi32*(a, b: M256i, n: cint): M256i {.importc: "_mm256_blend_epi32".}
proc mm256_slli_epi16*(a: M256i, n: cint): M256i {.importc: "_mm256_slli_epi16".}
proc mm256_slli_epi32*(a: M256i, n: cint): M256i {.importc: "_mm256_slli_epi32".}
proc mm256_srli_epi16*(a: M256i, n: cint): M256i {.importc: "_mm256_srli_epi16".}
proc mm256_srli_epi32*(a: M256i, n: cint): M256i {.importc: "_mm256_srli_epi32".}
proc mm256_srai_epi16*(a: M256i, n: cint): M256i {.importc: "_mm256_srai_epi16".}
proc mm256_srai_epi32*(a: M256i, n: cint): M256i {.importc: "_mm256_srai_epi32".}
proc mm256_shuffle_epi32*(a: M256i, n: cint): M256i {.importc: "_mm256_shuffle_epi32".}
proc mm256_shuffle_epi8*(a, b: M256i): M256i {.importc: "_mm256_shuffle_epi8".}
proc mm256_packus_epi16*(a, b: M256i): M256i {.importc: "_mm256_packus_epi16".}
proc mm256_packus_epi32*(a, b: M256i): M256i {.importc: "_mm256_packus_epi32".}
proc mm256_packs_epi16*(a, b: M256i): M256i {.importc: "_mm256_packs_epi16".}
proc mm256_packs_epi32*(a, b: M256i): M256i {.importc: "_mm256_packs_epi32".}
proc mm256_mulhi_epu16*(a, b: M256i): M256i {.importc: "_mm256_mulhi_epu16".}
proc mm256_mullo_epi16*(a, b: M256i): M256i {.importc: "_mm256_mullo_epi16".}
proc mm256_mullo_epi32*(a, b: M256i): M256i {.importc: "_mm256_mullo_epi32".}
proc mm256_madd_epi16*(a, b: M256i): M256i {.importc: "_mm256_madd_epi16".}
proc mm256_maddubs_epi16*(a, b: M256i): M256i {.importc: "_mm256_maddubs_epi16".}
proc mm_loadu_si128*(p: pointer): M128i {.importc: "_mm_loadu_si128".}
proc mm_storeu_si128*(p: pointer, a: M128i) {.importc: "_mm_storeu_si128".}
proc mm_setzero_si128*(): M128i {.importc: "_mm_setzero_si128".}
proc mm_set1_epi8*(x: int8): M128i {.importc: "_mm_set1_epi8".}
proc mm_set1_epi16*(x: int16): M128i {.importc: "_mm_set1_epi16".}
proc mm_set1_epi32*(x: int32): M128i {.importc: "_mm_set1_epi32".}
proc mm_and_si128*(a, b: M128i): M128i {.importc: "_mm_and_si128".}
proc mm_or_si128*(a, b: M128i): M128i {.importc: "_mm_or_si128".}
proc mm_xor_si128*(a, b: M128i): M128i {.importc: "_mm_xor_si128".}
proc mm_andnot_si128*(a, b: M128i): M128i {.importc: "_mm_andnot_si128".}
proc mm_add_epi8*(a, b: M128i): M128i {.importc: "_mm_add_epi8".}
proc mm_add_epi16*(a, b: M128i): M128i {.importc: "_mm_add_epi16".}
proc mm_add_epi32*(a, b: M128i): M128i {.importc: "_mm_add_epi32".}
proc mm_sub_epi8*(a, b: M128i): M128i {.importc: "_mm_sub_epi8".}
proc mm_sub_epi16*(a, b: M128i): M128i {.importc: "_mm_sub_epi16".}
proc mm_sub_epi32*(a, b: M128i): M128i {.importc: "_mm_sub_epi32".}
proc mm_adds_epi8*(a, b: M128i): M128i {.importc: "_mm_adds_epi8".}
proc mm_adds_epu8*(a, b: M128i): M128i {.importc: "_mm_adds_epu8".}
proc mm_adds_epi16*(a, b: M128i): M128i {.importc: "_mm_adds_epi16".}
proc mm_adds_epu16*(a, b: M128i): M128i {.importc: "_mm_adds_epu16".}
proc mm_subs_epi8*(a, b: M128i): M128i {.importc: "_mm_subs_epi8".}
proc mm_subs_epu8*(a, b: M128i): M128i {.importc: "_mm_subs_epu8".}
proc mm_subs_epi16*(a, b: M128i): M128i {.importc: "_mm_subs_epi16".}
proc mm_subs_epu16*(a, b: M128i): M128i {.importc: "_mm_subs_epu16".}
proc mm_min_epu8*(a, b: M128i): M128i {.importc: "_mm_min_epu8".}
proc mm_max_epu8*(a, b: M128i): M128i {.importc: "_mm_max_epu8".}
proc mm_min_epi16*(a, b: M128i): M128i {.importc: "_mm_min_epi16".}
proc mm_max_epi16*(a, b: M128i): M128i {.importc: "_mm_max_epi16".}
proc mm_min_epi32*(a, b: M128i): M128i {.importc: "_mm_min_epi32".}
proc mm_max_epi32*(a, b: M128i): M128i {.importc: "_mm_max_epi32".}
proc mm_avg_epu8*(a, b: M128i): M128i {.importc: "_mm_avg_epu8".}
proc mm_cmpeq_epi8*(a, b: M128i): M128i {.importc: "_mm_cmpeq_epi8".}
proc mm_cmpeq_epi16*(a, b: M128i): M128i {.importc: "_mm_cmpeq_epi16".}
proc mm_cmpeq_epi32*(a, b: M128i): M128i {.importc: "_mm_cmpeq_epi32".}
proc mm_cmpgt_epi8*(a, b: M128i): M128i {.importc: "_mm_cmpgt_epi8".}
proc mm_cmpgt_epi16*(a, b: M128i): M128i {.importc: "_mm_cmpgt_epi16".}
proc mm_cmpgt_epi32*(a, b: M128i): M128i {.importc: "_mm_cmpgt_epi32".}
proc mm_abs_epi8*(a: M128i): M128i {.importc: "_mm_abs_epi8".}
proc mm_abs_epi16*(a: M128i): M128i {.importc: "_mm_abs_epi16".}
proc mm_abs_epi32*(a: M128i): M128i {.importc: "_mm_abs_epi32".}
proc mm_unpacklo_epi8*(a, b: M128i): M128i {.importc: "_mm_unpacklo_epi8".}
proc mm_unpackhi_epi8*(a, b: M128i): M128i {.importc: "_mm_unpackhi_epi8".}
proc mm_unpacklo_epi16*(a, b: M128i): M128i {.importc: "_mm_unpacklo_epi16".}
proc mm_unpackhi_epi16*(a, b: M128i): M128i {.importc: "_mm_unpackhi_epi16".}
proc mm_unpacklo_epi32*(a, b: M128i): M128i {.importc: "_mm_unpacklo_epi32".}
proc mm_unpackhi_epi32*(a, b: M128i): M128i {.importc: "_mm_unpackhi_epi32".}
proc mm_unpacklo_epi64*(a, b: M128i): M128i {.importc: "_mm_unpacklo_epi64".}
proc mm_unpackhi_epi64*(a, b: M128i): M128i {.importc: "_mm_unpackhi_epi64".}
proc mm_blendv_epi8*(a, b, mask: M128i): M128i {.importc: "_mm_blendv_epi8".}
proc mm_alignr_epi8*(a, b: M128i, n: cint): M128i {.importc: "_mm_alignr_epi8".}
proc mm_blend_epi16*(a, b: M128i, n: cint): M128i {.importc: "_mm_blend_epi16".}
proc mm_blend_epi32*(a, b: M128i, n: cint): M128i {.importc: "_mm_blend_epi32".}
proc mm_slli_epi16*(a: M128i, n: cint): M128i {.importc: "_mm_slli_epi16".}
proc mm_slli_epi32*(a: M128i, n: cint): M128i {.importc: "_mm_slli_epi32".}
proc mm_srli_epi16*(a: M128i, n: cint): M128i {.importc: "_mm_srli_epi16".}
proc mm_srli_epi32*(a: M128i, n: cint): M128i {.importc: "_mm_srli_epi32".}
proc mm_srai_epi16*(a: M128i, n: cint): M128i {.importc: "_mm_srai_epi16".}
proc mm_srai_epi32*(a: M128i, n: cint): M128i {.importc: "_mm_srai_epi32".}
proc mm_shuffle_epi32*(a: M128i, n: cint): M128i {.importc: "_mm_shuffle_epi32".}
proc mm_shuffle_epi8*(a, b: M128i): M128i {.importc: "_mm_shuffle_epi8".}
proc mm_packus_epi16*(a, b: M128i): M128i {.importc: "_mm_packus_epi16".}
proc mm_packus_epi32*(a, b: M128i): M128i {.importc: "_mm_packus_epi32".}
proc mm_packs_epi16*(a, b: M128i): M128i {.importc: "_mm_packs_epi16".}
proc mm_packs_epi32*(a, b: M128i): M128i {.importc: "_mm_packs_epi32".}
proc mm_mulhi_epu16*(a, b: M128i): M128i {.importc: "_mm_mulhi_epu16".}
proc mm_mullo_epi16*(a, b: M128i): M128i {.importc: "_mm_mullo_epi16".}
proc mm_mullo_epi32*(a, b: M128i): M128i {.importc: "_mm_mullo_epi32".}
proc mm_madd_epi16*(a, b: M128i): M128i {.importc: "_mm_madd_epi16".}
proc mm_maddubs_epi16*(a, b: M128i): M128i {.importc: "_mm_maddubs_epi16".}
proc mm256_bslli_epi128*(a: M256i, n: cint): M256i {.importc: "_mm256_bslli_epi128".}
proc mm256_bsrli_epi128*(a: M256i, n: cint): M256i {.importc: "_mm256_bsrli_epi128".}
proc mm_bslli_si128*(a: M128i, n: cint): M128i {.importc: "_mm_bslli_si128".}
proc mm_bsrli_si128*(a: M128i, n: cint): M128i {.importc: "_mm_bsrli_si128".}
proc mm256_permute2x128_si256*(a, b: M256i, n: cint): M256i {.importc: "_mm256_permute2x128_si256".}
proc mm256_permute4x64_epi64*(a: M256i, n: cint): M256i {.importc: "_mm256_permute4x64_epi64".}
proc mm256_permutevar8x32_epi32*(a, b: M256i): M256i {.importc: "_mm256_permutevar8x32_epi32".}
proc mm256_cvtepu8_epi16*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi16".}
proc mm256_cvtepu8_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi32".}
proc mm256_cvtepi16_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepi16_epi32".}
proc mm256_cvtepi32_ps*(a: M256i): M256 {.importc: "_mm256_cvtepi32_ps".}
proc mm256_cvttps_epi32*(a: M256): M256i {.importc: "_mm256_cvttps_epi32".}
proc mm256_fmadd_ps*(a, b, c: M256): M256 {.importc: "_mm256_fmadd_ps".}
proc mm256_fnmadd_ps*(a, b, c: M256): M256 {.importc: "_mm256_fnmadd_ps".}
proc mm256_div_ps*(a, b: M256): M256 {.importc: "_mm256_div_ps".}
proc mm256_mul_ps*(a, b: M256): M256 {.importc: "_mm256_mul_ps".}
proc mm256_add_ps*(a, b: M256): M256 {.importc: "_mm256_add_ps".}
proc mm256_sub_ps*(a, b: M256): M256 {.importc: "_mm256_sub_ps".}
proc mm256_cmp_ps*(a, b: M256, n: cint): M256 {.importc: "_mm256_cmp_ps".}
proc mm256_loadu_ps*(p: pointer): M256 {.importc: "_mm256_loadu_ps".}
proc mm256_storeu_ps*(p: pointer, a: M256) {.importc: "_mm256_storeu_ps".}
proc mm256_set1_ps*(x: float32): M256 {.importc: "_mm256_set1_ps".}
proc mm256_setzero_ps*(): M256 {.importc: "_mm256_setzero_ps".}
proc mm256_castsi256_si128*(a: M256i): M128i {.importc: "_mm256_castsi256_si128".}
proc mm256_castsi128_si256*(a: M128i): M256i {.importc: "_mm256_castsi128_si256".}
proc mm256_castsi256_ps*(a: M256i): M256 {.importc: "_mm256_castsi256_ps".}
proc mm256_castps_si256*(a: M256): M256i {.importc: "_mm256_castps_si256".}
proc mm256_extracti128_si256*(a: M256i, n: cint): M128i {.importc: "_mm256_extracti128_si256".}
proc mm256_inserti128_si256*(a: M256i, b: M128i, n: cint): M256i {.importc: "_mm256_inserti128_si256".}
proc mm256_broadcastsi128_si256*(a: M128i): M256i {.importc: "_mm256_broadcastsi128_si256".}
proc mm256_broadcastb_epi8*(a: M128i): M256i {.importc: "_mm256_broadcastb_epi8".}
proc mm256_broadcastw_epi16*(a: M128i): M256i {.importc: "_mm256_broadcastw_epi16".}
proc mm256_broadcastd_epi32*(a: M128i): M256i {.importc: "_mm256_broadcastd_epi32".}
proc mm256_movemask_epi8*(a: M256i): int32 {.importc: "_mm256_movemask_epi8".}
proc mm256_testz_si256*(a, b: M256i): cint {.importc: "_mm256_testz_si256".}
proc mm_cvtsi32_si128*(x: int32): M128i {.importc: "_mm_cvtsi32_si128".}
proc mm_cvtsi128_si32*(a: M128i): int32 {.importc: "_mm_cvtsi128_si32".}
{.pop.}
