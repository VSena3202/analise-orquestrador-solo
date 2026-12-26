## Bindings AVX2/FMA/SSE (nomes Intel sem o "_" inicial). Exige -mavx2 -mfma (main.nim).
## Uso barato (sem nimZeroMem nem temporários em memória):
##   var acc {.noinit.}: M256i          # sempre {.noinit.} em `var`
##   acc = mm256_setzero_si256()        # `let x = mm256_...(...)` também serve
##   proc f(a: M256i): M256i {.inline, noinit.}   # {.noinit.} em procs que devolvem vetor
##   var p = cast[uint](buf); while p < fim: mm256_storeu_si256(cast[pointer](p), v); p += 32
## Helpers em laços quentes: prefira `template` (chamada de proc Nim deixa checagem de erro).
## Sem seqs nem arrays de vetores. Imediatos são templates com `static[int]`: passe literal ou const.
## Contagem variável de shift: mm256_sll_*/srl_*/sra_* (XMM) ou sllv/srlv/srav.
## Constantes de set/set1 usam tipos C com sinal (use cast[int8](200u8) se preciso).

type
  M256i* {.importc: "__m256i", header: "immintrin.h", bycopy.} = object
  M256* {.importc: "__m256", header: "immintrin.h", bycopy.} = object
  M128i* {.importc: "__m128i", header: "immintrin.h", bycopy.} = object
  M128* {.importc: "__m128", header: "immintrin.h", bycopy.} = object


# --- 256 bits ---
proc mm256_load_si256*(a: pointer): M256i {.importc: "_mm256_load_si256", header: "immintrin.h".}
proc mm256_loadu_si256*(a: pointer): M256i {.importc: "_mm256_loadu_si256", header: "immintrin.h".}
proc mm256_store_si256*(a: pointer, b: M256i) {.importc: "_mm256_store_si256", header: "immintrin.h".}
proc mm256_storeu_si256*(a: pointer, b: M256i) {.importc: "_mm256_storeu_si256", header: "immintrin.h".}
proc mm256_load_ps*(a: pointer): M256 {.importc: "_mm256_load_ps", header: "immintrin.h".}
proc mm256_loadu_ps*(a: pointer): M256 {.importc: "_mm256_loadu_ps", header: "immintrin.h".}
proc mm256_store_ps*(a: pointer, b: M256) {.importc: "_mm256_store_ps", header: "immintrin.h".}
proc mm256_storeu_ps*(a: pointer, b: M256) {.importc: "_mm256_storeu_ps", header: "immintrin.h".}
proc mm256_setzero_si256*(): M256i {.importc: "_mm256_setzero_si256", header: "immintrin.h".}
proc mm256_setzero_ps*(): M256 {.importc: "_mm256_setzero_ps", header: "immintrin.h".}
proc mm256_set1_epi8*(a: int8): M256i {.importc: "_mm256_set1_epi8", header: "immintrin.h".}
proc mm256_set1_epi16*(a: int16): M256i {.importc: "_mm256_set1_epi16", header: "immintrin.h".}
proc mm256_set1_epi32*(a: cint): M256i {.importc: "_mm256_set1_epi32", header: "immintrin.h".}
proc mm256_set1_epi64x*(a: int64): M256i {.importc: "_mm256_set1_epi64x", header: "immintrin.h".}
proc mm256_set1_ps*(a: cfloat): M256 {.importc: "_mm256_set1_ps", header: "immintrin.h".}
proc mm256_setr_epi8*(e0: int8, e1: int8, e2: int8, e3: int8, e4: int8, e5: int8, e6: int8, e7: int8, e8: int8, e9: int8, e10: int8, e11: int8, e12: int8, e13: int8, e14: int8, e15: int8, e16: int8, e17: int8, e18: int8, e19: int8, e20: int8, e21: int8, e22: int8, e23: int8, e24: int8, e25: int8, e26: int8, e27: int8, e28: int8, e29: int8, e30: int8, e31: int8): M256i {.importc: "_mm256_setr_epi8", header: "immintrin.h".}
proc mm256_setr_epi16*(e0: int16, e1: int16, e2: int16, e3: int16, e4: int16, e5: int16, e6: int16, e7: int16, e8: int16, e9: int16, e10: int16, e11: int16, e12: int16, e13: int16, e14: int16, e15: int16): M256i {.importc: "_mm256_setr_epi16", header: "immintrin.h".}
proc mm256_setr_epi32*(a: cint, b: cint, c: cint, d: cint, e: cint, f: cint, g: cint, h: cint): M256i {.importc: "_mm256_setr_epi32", header: "immintrin.h".}
proc mm256_add_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_add_epi8", header: "immintrin.h".}
proc mm256_add_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_add_epi16", header: "immintrin.h".}
proc mm256_add_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_add_epi32", header: "immintrin.h".}
proc mm256_add_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_add_epi64", header: "immintrin.h".}
proc mm256_adds_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_adds_epi8", header: "immintrin.h".}
proc mm256_adds_epu8*(a: M256i, b: M256i): M256i {.importc: "_mm256_adds_epu8", header: "immintrin.h".}
proc mm256_adds_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_adds_epi16", header: "immintrin.h".}
proc mm256_adds_epu16*(a: M256i, b: M256i): M256i {.importc: "_mm256_adds_epu16", header: "immintrin.h".}
proc mm256_sub_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_sub_epi8", header: "immintrin.h".}
proc mm256_sub_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_sub_epi16", header: "immintrin.h".}
proc mm256_sub_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_sub_epi32", header: "immintrin.h".}
proc mm256_sub_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_sub_epi64", header: "immintrin.h".}
proc mm256_subs_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_subs_epi8", header: "immintrin.h".}
proc mm256_subs_epu8*(a: M256i, b: M256i): M256i {.importc: "_mm256_subs_epu8", header: "immintrin.h".}
proc mm256_subs_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_subs_epi16", header: "immintrin.h".}
proc mm256_subs_epu16*(a: M256i, b: M256i): M256i {.importc: "_mm256_subs_epu16", header: "immintrin.h".}
proc mm256_min_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_min_epi8", header: "immintrin.h".}
proc mm256_min_epu8*(a: M256i, b: M256i): M256i {.importc: "_mm256_min_epu8", header: "immintrin.h".}
proc mm256_min_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_min_epi16", header: "immintrin.h".}
proc mm256_min_epu16*(a: M256i, b: M256i): M256i {.importc: "_mm256_min_epu16", header: "immintrin.h".}
proc mm256_min_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_min_epi32", header: "immintrin.h".}
proc mm256_min_epu32*(a: M256i, b: M256i): M256i {.importc: "_mm256_min_epu32", header: "immintrin.h".}
proc mm256_max_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_max_epi8", header: "immintrin.h".}
proc mm256_max_epu8*(a: M256i, b: M256i): M256i {.importc: "_mm256_max_epu8", header: "immintrin.h".}
proc mm256_max_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_max_epi16", header: "immintrin.h".}
proc mm256_max_epu16*(a: M256i, b: M256i): M256i {.importc: "_mm256_max_epu16", header: "immintrin.h".}
proc mm256_max_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_max_epi32", header: "immintrin.h".}
proc mm256_max_epu32*(a: M256i, b: M256i): M256i {.importc: "_mm256_max_epu32", header: "immintrin.h".}
proc mm256_avg_epu8*(a: M256i, b: M256i): M256i {.importc: "_mm256_avg_epu8", header: "immintrin.h".}
proc mm256_avg_epu16*(a: M256i, b: M256i): M256i {.importc: "_mm256_avg_epu16", header: "immintrin.h".}
proc mm256_sign_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_sign_epi8", header: "immintrin.h".}
proc mm256_sign_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_sign_epi16", header: "immintrin.h".}
proc mm256_sign_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_sign_epi32", header: "immintrin.h".}
proc mm256_and_si256*(a: M256i, b: M256i): M256i {.importc: "_mm256_and_si256", header: "immintrin.h".}
proc mm256_or_si256*(a: M256i, b: M256i): M256i {.importc: "_mm256_or_si256", header: "immintrin.h".}
proc mm256_xor_si256*(a: M256i, b: M256i): M256i {.importc: "_mm256_xor_si256", header: "immintrin.h".}
proc mm256_andnot_si256*(a: M256i, b: M256i): M256i {.importc: "_mm256_andnot_si256", header: "immintrin.h".}
proc mm256_mullo_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_mullo_epi16", header: "immintrin.h".}
proc mm256_mullo_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_mullo_epi32", header: "immintrin.h".}
proc mm256_mulhi_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_mulhi_epi16", header: "immintrin.h".}
proc mm256_mulhi_epu16*(a: M256i, b: M256i): M256i {.importc: "_mm256_mulhi_epu16", header: "immintrin.h".}
proc mm256_mulhrs_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_mulhrs_epi16", header: "immintrin.h".}
proc mm256_mul_epu32*(a: M256i, b: M256i): M256i {.importc: "_mm256_mul_epu32", header: "immintrin.h".}
proc mm256_maddubs_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_maddubs_epi16", header: "immintrin.h".}
proc mm256_madd_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_madd_epi16", header: "immintrin.h".}
proc mm256_shuffle_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_shuffle_epi8", header: "immintrin.h".}
proc mm256_sad_epu8*(a: M256i, b: M256i): M256i {.importc: "_mm256_sad_epu8", header: "immintrin.h".}
proc mm256_hadd_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_hadd_epi16", header: "immintrin.h".}
proc mm256_hadd_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_hadd_epi32", header: "immintrin.h".}
proc mm256_packs_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_packs_epi16", header: "immintrin.h".}
proc mm256_packs_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_packs_epi32", header: "immintrin.h".}
proc mm256_packus_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_packus_epi16", header: "immintrin.h".}
proc mm256_packus_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_packus_epi32", header: "immintrin.h".}
proc mm256_cmpeq_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpeq_epi8", header: "immintrin.h".}
proc mm256_cmpgt_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpgt_epi8", header: "immintrin.h".}
proc mm256_unpacklo_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpacklo_epi8", header: "immintrin.h".}
proc mm256_unpackhi_epi8*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpackhi_epi8", header: "immintrin.h".}
proc mm256_cmpeq_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpeq_epi16", header: "immintrin.h".}
proc mm256_cmpgt_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpgt_epi16", header: "immintrin.h".}
proc mm256_unpacklo_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpacklo_epi16", header: "immintrin.h".}
proc mm256_unpackhi_epi16*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpackhi_epi16", header: "immintrin.h".}
proc mm256_cmpeq_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpeq_epi32", header: "immintrin.h".}
proc mm256_cmpgt_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpgt_epi32", header: "immintrin.h".}
proc mm256_unpacklo_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpacklo_epi32", header: "immintrin.h".}
proc mm256_unpackhi_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpackhi_epi32", header: "immintrin.h".}
proc mm256_cmpeq_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpeq_epi64", header: "immintrin.h".}
proc mm256_cmpgt_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_cmpgt_epi64", header: "immintrin.h".}
proc mm256_unpacklo_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpacklo_epi64", header: "immintrin.h".}
proc mm256_unpackhi_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_unpackhi_epi64", header: "immintrin.h".}
proc mm256_abs_epi8*(a: M256i): M256i {.importc: "_mm256_abs_epi8", header: "immintrin.h".}
proc mm256_abs_epi16*(a: M256i): M256i {.importc: "_mm256_abs_epi16", header: "immintrin.h".}
proc mm256_abs_epi32*(a: M256i): M256i {.importc: "_mm256_abs_epi32", header: "immintrin.h".}
proc mm256_blendv_epi8*(a: M256i, b: M256i, c: M256i): M256i {.importc: "_mm256_blendv_epi8", header: "immintrin.h".}
proc mm256_blend_epi16Raw(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_blend_epi16", header: "immintrin.h".}
template mm256_blend_epi16*(a: M256i, b: M256i, imm: static[int]): M256i =
  mm256_blend_epi16Raw(a, b, cint(imm))
proc mm256_blend_epi32Raw(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_blend_epi32", header: "immintrin.h".}
template mm256_blend_epi32*(a: M256i, b: M256i, imm: static[int]): M256i =
  mm256_blend_epi32Raw(a, b, cint(imm))
proc mm256_movemask_epi8*(a: M256i): cint {.importc: "_mm256_movemask_epi8", header: "immintrin.h".}
proc mm256_movemask_ps*(a: M256): cint {.importc: "_mm256_movemask_ps", header: "immintrin.h".}
proc mm256_slli_epi16Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_epi16", header: "immintrin.h".}
template mm256_slli_epi16*(a: M256i, imm: static[int]): M256i =
  mm256_slli_epi16Raw(a, cint(imm))
proc mm256_srli_epi16Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_epi16", header: "immintrin.h".}
template mm256_srli_epi16*(a: M256i, imm: static[int]): M256i =
  mm256_srli_epi16Raw(a, cint(imm))
proc mm256_sll_epi16*(a: M256i, b: M128i): M256i {.importc: "_mm256_sll_epi16", header: "immintrin.h".}
proc mm256_srl_epi16*(a: M256i, b: M128i): M256i {.importc: "_mm256_srl_epi16", header: "immintrin.h".}
proc mm256_slli_epi32Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_epi32", header: "immintrin.h".}
template mm256_slli_epi32*(a: M256i, imm: static[int]): M256i =
  mm256_slli_epi32Raw(a, cint(imm))
proc mm256_srli_epi32Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_epi32", header: "immintrin.h".}
template mm256_srli_epi32*(a: M256i, imm: static[int]): M256i =
  mm256_srli_epi32Raw(a, cint(imm))
proc mm256_sll_epi32*(a: M256i, b: M128i): M256i {.importc: "_mm256_sll_epi32", header: "immintrin.h".}
proc mm256_srl_epi32*(a: M256i, b: M128i): M256i {.importc: "_mm256_srl_epi32", header: "immintrin.h".}
proc mm256_slli_epi64Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_epi64", header: "immintrin.h".}
template mm256_slli_epi64*(a: M256i, imm: static[int]): M256i =
  mm256_slli_epi64Raw(a, cint(imm))
proc mm256_srli_epi64Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_epi64", header: "immintrin.h".}
template mm256_srli_epi64*(a: M256i, imm: static[int]): M256i =
  mm256_srli_epi64Raw(a, cint(imm))
proc mm256_sll_epi64*(a: M256i, b: M128i): M256i {.importc: "_mm256_sll_epi64", header: "immintrin.h".}
proc mm256_srl_epi64*(a: M256i, b: M128i): M256i {.importc: "_mm256_srl_epi64", header: "immintrin.h".}
proc mm256_srai_epi16Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_srai_epi16", header: "immintrin.h".}
template mm256_srai_epi16*(a: M256i, imm: static[int]): M256i =
  mm256_srai_epi16Raw(a, cint(imm))
proc mm256_sra_epi16*(a: M256i, b: M128i): M256i {.importc: "_mm256_sra_epi16", header: "immintrin.h".}
proc mm256_srai_epi32Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_srai_epi32", header: "immintrin.h".}
template mm256_srai_epi32*(a: M256i, imm: static[int]): M256i =
  mm256_srai_epi32Raw(a, cint(imm))
proc mm256_sra_epi32*(a: M256i, b: M128i): M256i {.importc: "_mm256_sra_epi32", header: "immintrin.h".}
proc mm256_sllv_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_sllv_epi32", header: "immintrin.h".}
proc mm256_sllv_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_sllv_epi64", header: "immintrin.h".}
proc mm256_srlv_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_srlv_epi32", header: "immintrin.h".}
proc mm256_srlv_epi64*(a: M256i, b: M256i): M256i {.importc: "_mm256_srlv_epi64", header: "immintrin.h".}
proc mm256_srav_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_srav_epi32", header: "immintrin.h".}
proc mm256_slli_si256Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_si256", header: "immintrin.h".}
template mm256_slli_si256*(a: M256i, imm: static[int]): M256i =
  mm256_slli_si256Raw(a, cint(imm))
proc mm256_srli_si256Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_si256", header: "immintrin.h".}
template mm256_srli_si256*(a: M256i, imm: static[int]): M256i =
  mm256_srli_si256Raw(a, cint(imm))
proc mm256_alignr_epi8Raw(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_alignr_epi8", header: "immintrin.h".}
template mm256_alignr_epi8*(a: M256i, b: M256i, imm: static[int]): M256i =
  mm256_alignr_epi8Raw(a, b, cint(imm))
proc mm256_shuffle_epi32Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_shuffle_epi32", header: "immintrin.h".}
template mm256_shuffle_epi32*(a: M256i, imm: static[int]): M256i =
  mm256_shuffle_epi32Raw(a, cint(imm))
proc mm256_shufflelo_epi16Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_shufflelo_epi16", header: "immintrin.h".}
template mm256_shufflelo_epi16*(a: M256i, imm: static[int]): M256i =
  mm256_shufflelo_epi16Raw(a, cint(imm))
proc mm256_shufflehi_epi16Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_shufflehi_epi16", header: "immintrin.h".}
template mm256_shufflehi_epi16*(a: M256i, imm: static[int]): M256i =
  mm256_shufflehi_epi16Raw(a, cint(imm))
proc mm256_cvtepu8_epi16*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi16", header: "immintrin.h".}
proc mm256_cvtepi8_epi16*(a: M128i): M256i {.importc: "_mm256_cvtepi8_epi16", header: "immintrin.h".}
proc mm256_cvtepu8_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi32", header: "immintrin.h".}
proc mm256_cvtepi8_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepi8_epi32", header: "immintrin.h".}
proc mm256_cvtepu16_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepu16_epi32", header: "immintrin.h".}
proc mm256_cvtepi16_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepi16_epi32", header: "immintrin.h".}
proc mm256_cvtepu32_epi64*(a: M128i): M256i {.importc: "_mm256_cvtepu32_epi64", header: "immintrin.h".}
proc mm256_cvtepi32_epi64*(a: M128i): M256i {.importc: "_mm256_cvtepi32_epi64", header: "immintrin.h".}
proc mm256_cvtepi32_ps*(a: M256i): M256 {.importc: "_mm256_cvtepi32_ps", header: "immintrin.h".}
proc mm256_cvttps_epi32*(a: M256): M256i {.importc: "_mm256_cvttps_epi32", header: "immintrin.h".}
proc mm256_cvtps_epi32*(a: M256): M256i {.importc: "_mm256_cvtps_epi32", header: "immintrin.h".}
proc mm256_add_ps*(a: M256, b: M256): M256 {.importc: "_mm256_add_ps", header: "immintrin.h".}
proc mm256_sub_ps*(a: M256, b: M256): M256 {.importc: "_mm256_sub_ps", header: "immintrin.h".}
proc mm256_mul_ps*(a: M256, b: M256): M256 {.importc: "_mm256_mul_ps", header: "immintrin.h".}
proc mm256_div_ps*(a: M256, b: M256): M256 {.importc: "_mm256_div_ps", header: "immintrin.h".}
proc mm256_min_ps*(a: M256, b: M256): M256 {.importc: "_mm256_min_ps", header: "immintrin.h".}
proc mm256_max_ps*(a: M256, b: M256): M256 {.importc: "_mm256_max_ps", header: "immintrin.h".}
proc mm256_and_ps*(a: M256, b: M256): M256 {.importc: "_mm256_and_ps", header: "immintrin.h".}
proc mm256_or_ps*(a: M256, b: M256): M256 {.importc: "_mm256_or_ps", header: "immintrin.h".}
proc mm256_xor_ps*(a: M256, b: M256): M256 {.importc: "_mm256_xor_ps", header: "immintrin.h".}
proc mm256_andnot_ps*(a: M256, b: M256): M256 {.importc: "_mm256_andnot_ps", header: "immintrin.h".}
proc mm256_fmadd_ps*(a: M256, b: M256, c: M256): M256 {.importc: "_mm256_fmadd_ps", header: "immintrin.h".}
proc mm256_fmsub_ps*(a: M256, b: M256, c: M256): M256 {.importc: "_mm256_fmsub_ps", header: "immintrin.h".}
proc mm256_fnmadd_ps*(a: M256, b: M256, c: M256): M256 {.importc: "_mm256_fnmadd_ps", header: "immintrin.h".}
proc mm256_sqrt_ps*(a: M256): M256 {.importc: "_mm256_sqrt_ps", header: "immintrin.h".}
proc mm256_rcp_ps*(a: M256): M256 {.importc: "_mm256_rcp_ps", header: "immintrin.h".}
proc mm256_blendv_ps*(a: M256, b: M256, c: M256): M256 {.importc: "_mm256_blendv_ps", header: "immintrin.h".}
proc mm256_testz_si256*(a: M256i, b: M256i): cint {.importc: "_mm256_testz_si256", header: "immintrin.h".}
proc mm256_broadcastb_epi8*(a: M128i): M256i {.importc: "_mm256_broadcastb_epi8", header: "immintrin.h".}
proc mm256_broadcastw_epi16*(a: M128i): M256i {.importc: "_mm256_broadcastw_epi16", header: "immintrin.h".}
proc mm256_broadcastd_epi32*(a: M128i): M256i {.importc: "_mm256_broadcastd_epi32", header: "immintrin.h".}
proc mm256_broadcastq_epi64*(a: M128i): M256i {.importc: "_mm256_broadcastq_epi64", header: "immintrin.h".}

# --- 128 bits ---
proc mm_load_si128*(a: pointer): M128i {.importc: "_mm_load_si128", header: "immintrin.h".}
proc mm_loadu_si128*(a: pointer): M128i {.importc: "_mm_loadu_si128", header: "immintrin.h".}
proc mm_store_si128*(a: pointer, b: M128i) {.importc: "_mm_store_si128", header: "immintrin.h".}
proc mm_storeu_si128*(a: pointer, b: M128i) {.importc: "_mm_storeu_si128", header: "immintrin.h".}
proc mm_load_ps*(a: pointer): M128 {.importc: "_mm_load_ps", header: "immintrin.h".}
proc mm_loadu_ps*(a: pointer): M128 {.importc: "_mm_loadu_ps", header: "immintrin.h".}
proc mm_store_ps*(a: pointer, b: M128) {.importc: "_mm_store_ps", header: "immintrin.h".}
proc mm_storeu_ps*(a: pointer, b: M128) {.importc: "_mm_storeu_ps", header: "immintrin.h".}
proc mm_setzero_si128*(): M128i {.importc: "_mm_setzero_si128", header: "immintrin.h".}
proc mm_setzero_ps*(): M128 {.importc: "_mm_setzero_ps", header: "immintrin.h".}
proc mm_set1_epi8*(a: int8): M128i {.importc: "_mm_set1_epi8", header: "immintrin.h".}
proc mm_set1_epi16*(a: int16): M128i {.importc: "_mm_set1_epi16", header: "immintrin.h".}
proc mm_set1_epi32*(a: cint): M128i {.importc: "_mm_set1_epi32", header: "immintrin.h".}
proc mm_set1_epi64x*(a: int64): M128i {.importc: "_mm_set1_epi64x", header: "immintrin.h".}
proc mm_set1_ps*(a: cfloat): M128 {.importc: "_mm_set1_ps", header: "immintrin.h".}
proc mm_setr_epi8*(e0: int8, e1: int8, e2: int8, e3: int8, e4: int8, e5: int8, e6: int8, e7: int8, e8: int8, e9: int8, e10: int8, e11: int8, e12: int8, e13: int8, e14: int8, e15: int8): M128i {.importc: "_mm_setr_epi8", header: "immintrin.h".}
proc mm_setr_epi16*(a: int16, b: int16, c: int16, d: int16, e: int16, f: int16, g: int16, h: int16): M128i {.importc: "_mm_setr_epi16", header: "immintrin.h".}
proc mm_setr_epi32*(a: cint, b: cint, c: cint, d: cint): M128i {.importc: "_mm_setr_epi32", header: "immintrin.h".}
proc mm_add_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_add_epi8", header: "immintrin.h".}
proc mm_add_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_add_epi16", header: "immintrin.h".}
proc mm_add_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_add_epi32", header: "immintrin.h".}
proc mm_add_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_add_epi64", header: "immintrin.h".}
proc mm_adds_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_adds_epi8", header: "immintrin.h".}
proc mm_adds_epu8*(a: M128i, b: M128i): M128i {.importc: "_mm_adds_epu8", header: "immintrin.h".}
proc mm_adds_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_adds_epi16", header: "immintrin.h".}
proc mm_adds_epu16*(a: M128i, b: M128i): M128i {.importc: "_mm_adds_epu16", header: "immintrin.h".}
proc mm_sub_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_sub_epi8", header: "immintrin.h".}
proc mm_sub_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_sub_epi16", header: "immintrin.h".}
proc mm_sub_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_sub_epi32", header: "immintrin.h".}
proc mm_sub_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_sub_epi64", header: "immintrin.h".}
proc mm_subs_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_subs_epi8", header: "immintrin.h".}
proc mm_subs_epu8*(a: M128i, b: M128i): M128i {.importc: "_mm_subs_epu8", header: "immintrin.h".}
proc mm_subs_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_subs_epi16", header: "immintrin.h".}
proc mm_subs_epu16*(a: M128i, b: M128i): M128i {.importc: "_mm_subs_epu16", header: "immintrin.h".}
proc mm_min_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_min_epi8", header: "immintrin.h".}
proc mm_min_epu8*(a: M128i, b: M128i): M128i {.importc: "_mm_min_epu8", header: "immintrin.h".}
proc mm_min_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_min_epi16", header: "immintrin.h".}
proc mm_min_epu16*(a: M128i, b: M128i): M128i {.importc: "_mm_min_epu16", header: "immintrin.h".}
proc mm_min_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_min_epi32", header: "immintrin.h".}
proc mm_min_epu32*(a: M128i, b: M128i): M128i {.importc: "_mm_min_epu32", header: "immintrin.h".}
proc mm_max_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_max_epi8", header: "immintrin.h".}
proc mm_max_epu8*(a: M128i, b: M128i): M128i {.importc: "_mm_max_epu8", header: "immintrin.h".}
proc mm_max_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_max_epi16", header: "immintrin.h".}
proc mm_max_epu16*(a: M128i, b: M128i): M128i {.importc: "_mm_max_epu16", header: "immintrin.h".}
proc mm_max_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_max_epi32", header: "immintrin.h".}
proc mm_max_epu32*(a: M128i, b: M128i): M128i {.importc: "_mm_max_epu32", header: "immintrin.h".}
proc mm_avg_epu8*(a: M128i, b: M128i): M128i {.importc: "_mm_avg_epu8", header: "immintrin.h".}
proc mm_avg_epu16*(a: M128i, b: M128i): M128i {.importc: "_mm_avg_epu16", header: "immintrin.h".}
proc mm_sign_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_sign_epi8", header: "immintrin.h".}
proc mm_sign_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_sign_epi16", header: "immintrin.h".}
proc mm_sign_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_sign_epi32", header: "immintrin.h".}
proc mm_and_si128*(a: M128i, b: M128i): M128i {.importc: "_mm_and_si128", header: "immintrin.h".}
proc mm_or_si128*(a: M128i, b: M128i): M128i {.importc: "_mm_or_si128", header: "immintrin.h".}
proc mm_xor_si128*(a: M128i, b: M128i): M128i {.importc: "_mm_xor_si128", header: "immintrin.h".}
proc mm_andnot_si128*(a: M128i, b: M128i): M128i {.importc: "_mm_andnot_si128", header: "immintrin.h".}
proc mm_mullo_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_mullo_epi16", header: "immintrin.h".}
proc mm_mullo_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_mullo_epi32", header: "immintrin.h".}
proc mm_mulhi_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_mulhi_epi16", header: "immintrin.h".}
proc mm_mulhi_epu16*(a: M128i, b: M128i): M128i {.importc: "_mm_mulhi_epu16", header: "immintrin.h".}
proc mm_mulhrs_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_mulhrs_epi16", header: "immintrin.h".}
proc mm_mul_epu32*(a: M128i, b: M128i): M128i {.importc: "_mm_mul_epu32", header: "immintrin.h".}
proc mm_maddubs_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_maddubs_epi16", header: "immintrin.h".}
proc mm_madd_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_madd_epi16", header: "immintrin.h".}
proc mm_shuffle_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_shuffle_epi8", header: "immintrin.h".}
proc mm_sad_epu8*(a: M128i, b: M128i): M128i {.importc: "_mm_sad_epu8", header: "immintrin.h".}
proc mm_hadd_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_hadd_epi16", header: "immintrin.h".}
proc mm_hadd_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_hadd_epi32", header: "immintrin.h".}
proc mm_packs_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_packs_epi16", header: "immintrin.h".}
proc mm_packs_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_packs_epi32", header: "immintrin.h".}
proc mm_packus_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_packus_epi16", header: "immintrin.h".}
proc mm_packus_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_packus_epi32", header: "immintrin.h".}
proc mm_cmpeq_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpeq_epi8", header: "immintrin.h".}
proc mm_cmpgt_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpgt_epi8", header: "immintrin.h".}
proc mm_unpacklo_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_unpacklo_epi8", header: "immintrin.h".}
proc mm_unpackhi_epi8*(a: M128i, b: M128i): M128i {.importc: "_mm_unpackhi_epi8", header: "immintrin.h".}
proc mm_cmpeq_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpeq_epi16", header: "immintrin.h".}
proc mm_cmpgt_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpgt_epi16", header: "immintrin.h".}
proc mm_unpacklo_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_unpacklo_epi16", header: "immintrin.h".}
proc mm_unpackhi_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_unpackhi_epi16", header: "immintrin.h".}
proc mm_cmpeq_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpeq_epi32", header: "immintrin.h".}
proc mm_cmpgt_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpgt_epi32", header: "immintrin.h".}
proc mm_unpacklo_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_unpacklo_epi32", header: "immintrin.h".}
proc mm_unpackhi_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_unpackhi_epi32", header: "immintrin.h".}
proc mm_cmpeq_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpeq_epi64", header: "immintrin.h".}
proc mm_cmpgt_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_cmpgt_epi64", header: "immintrin.h".}
proc mm_unpacklo_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_unpacklo_epi64", header: "immintrin.h".}
proc mm_unpackhi_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_unpackhi_epi64", header: "immintrin.h".}
proc mm_abs_epi8*(a: M128i): M128i {.importc: "_mm_abs_epi8", header: "immintrin.h".}
proc mm_abs_epi16*(a: M128i): M128i {.importc: "_mm_abs_epi16", header: "immintrin.h".}
proc mm_abs_epi32*(a: M128i): M128i {.importc: "_mm_abs_epi32", header: "immintrin.h".}
proc mm_blendv_epi8*(a: M128i, b: M128i, c: M128i): M128i {.importc: "_mm_blendv_epi8", header: "immintrin.h".}
proc mm_blend_epi16Raw(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_blend_epi16", header: "immintrin.h".}
template mm_blend_epi16*(a: M128i, b: M128i, imm: static[int]): M128i =
  mm_blend_epi16Raw(a, b, cint(imm))
proc mm_blend_epi32Raw(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_blend_epi32", header: "immintrin.h".}
template mm_blend_epi32*(a: M128i, b: M128i, imm: static[int]): M128i =
  mm_blend_epi32Raw(a, b, cint(imm))
proc mm_movemask_epi8*(a: M128i): cint {.importc: "_mm_movemask_epi8", header: "immintrin.h".}
proc mm_movemask_ps*(a: M128): cint {.importc: "_mm_movemask_ps", header: "immintrin.h".}
proc mm_slli_epi16Raw(a: M128i, imm: cint): M128i {.importc: "_mm_slli_epi16", header: "immintrin.h".}
template mm_slli_epi16*(a: M128i, imm: static[int]): M128i =
  mm_slli_epi16Raw(a, cint(imm))
proc mm_srli_epi16Raw(a: M128i, imm: cint): M128i {.importc: "_mm_srli_epi16", header: "immintrin.h".}
template mm_srli_epi16*(a: M128i, imm: static[int]): M128i =
  mm_srli_epi16Raw(a, cint(imm))
proc mm_sll_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_sll_epi16", header: "immintrin.h".}
proc mm_srl_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_srl_epi16", header: "immintrin.h".}
proc mm_slli_epi32Raw(a: M128i, imm: cint): M128i {.importc: "_mm_slli_epi32", header: "immintrin.h".}
template mm_slli_epi32*(a: M128i, imm: static[int]): M128i =
  mm_slli_epi32Raw(a, cint(imm))
proc mm_srli_epi32Raw(a: M128i, imm: cint): M128i {.importc: "_mm_srli_epi32", header: "immintrin.h".}
template mm_srli_epi32*(a: M128i, imm: static[int]): M128i =
  mm_srli_epi32Raw(a, cint(imm))
proc mm_sll_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_sll_epi32", header: "immintrin.h".}
proc mm_srl_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_srl_epi32", header: "immintrin.h".}
proc mm_slli_epi64Raw(a: M128i, imm: cint): M128i {.importc: "_mm_slli_epi64", header: "immintrin.h".}
template mm_slli_epi64*(a: M128i, imm: static[int]): M128i =
  mm_slli_epi64Raw(a, cint(imm))
proc mm_srli_epi64Raw(a: M128i, imm: cint): M128i {.importc: "_mm_srli_epi64", header: "immintrin.h".}
template mm_srli_epi64*(a: M128i, imm: static[int]): M128i =
  mm_srli_epi64Raw(a, cint(imm))
proc mm_sll_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_sll_epi64", header: "immintrin.h".}
proc mm_srl_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_srl_epi64", header: "immintrin.h".}
proc mm_srai_epi16Raw(a: M128i, imm: cint): M128i {.importc: "_mm_srai_epi16", header: "immintrin.h".}
template mm_srai_epi16*(a: M128i, imm: static[int]): M128i =
  mm_srai_epi16Raw(a, cint(imm))
proc mm_sra_epi16*(a: M128i, b: M128i): M128i {.importc: "_mm_sra_epi16", header: "immintrin.h".}
proc mm_srai_epi32Raw(a: M128i, imm: cint): M128i {.importc: "_mm_srai_epi32", header: "immintrin.h".}
template mm_srai_epi32*(a: M128i, imm: static[int]): M128i =
  mm_srai_epi32Raw(a, cint(imm))
proc mm_sra_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_sra_epi32", header: "immintrin.h".}
proc mm_sllv_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_sllv_epi32", header: "immintrin.h".}
proc mm_sllv_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_sllv_epi64", header: "immintrin.h".}
proc mm_srlv_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_srlv_epi32", header: "immintrin.h".}
proc mm_srlv_epi64*(a: M128i, b: M128i): M128i {.importc: "_mm_srlv_epi64", header: "immintrin.h".}
proc mm_srav_epi32*(a: M128i, b: M128i): M128i {.importc: "_mm_srav_epi32", header: "immintrin.h".}
proc mm_slli_si128Raw(a: M128i, imm: cint): M128i {.importc: "_mm_slli_si128", header: "immintrin.h".}
template mm_slli_si128*(a: M128i, imm: static[int]): M128i =
  mm_slli_si128Raw(a, cint(imm))
proc mm_srli_si128Raw(a: M128i, imm: cint): M128i {.importc: "_mm_srli_si128", header: "immintrin.h".}
template mm_srli_si128*(a: M128i, imm: static[int]): M128i =
  mm_srli_si128Raw(a, cint(imm))
proc mm_alignr_epi8Raw(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_alignr_epi8", header: "immintrin.h".}
template mm_alignr_epi8*(a: M128i, b: M128i, imm: static[int]): M128i =
  mm_alignr_epi8Raw(a, b, cint(imm))
proc mm_shuffle_epi32Raw(a: M128i, imm: cint): M128i {.importc: "_mm_shuffle_epi32", header: "immintrin.h".}
template mm_shuffle_epi32*(a: M128i, imm: static[int]): M128i =
  mm_shuffle_epi32Raw(a, cint(imm))
proc mm_shufflelo_epi16Raw(a: M128i, imm: cint): M128i {.importc: "_mm_shufflelo_epi16", header: "immintrin.h".}
template mm_shufflelo_epi16*(a: M128i, imm: static[int]): M128i =
  mm_shufflelo_epi16Raw(a, cint(imm))
proc mm_shufflehi_epi16Raw(a: M128i, imm: cint): M128i {.importc: "_mm_shufflehi_epi16", header: "immintrin.h".}
template mm_shufflehi_epi16*(a: M128i, imm: static[int]): M128i =
  mm_shufflehi_epi16Raw(a, cint(imm))
proc mm_cvtepu8_epi16*(a: M128i): M128i {.importc: "_mm_cvtepu8_epi16", header: "immintrin.h".}
proc mm_cvtepi8_epi16*(a: M128i): M128i {.importc: "_mm_cvtepi8_epi16", header: "immintrin.h".}
proc mm_cvtepu8_epi32*(a: M128i): M128i {.importc: "_mm_cvtepu8_epi32", header: "immintrin.h".}
proc mm_cvtepi8_epi32*(a: M128i): M128i {.importc: "_mm_cvtepi8_epi32", header: "immintrin.h".}
proc mm_cvtepu16_epi32*(a: M128i): M128i {.importc: "_mm_cvtepu16_epi32", header: "immintrin.h".}
proc mm_cvtepi16_epi32*(a: M128i): M128i {.importc: "_mm_cvtepi16_epi32", header: "immintrin.h".}
proc mm_cvtepu32_epi64*(a: M128i): M128i {.importc: "_mm_cvtepu32_epi64", header: "immintrin.h".}
proc mm_cvtepi32_epi64*(a: M128i): M128i {.importc: "_mm_cvtepi32_epi64", header: "immintrin.h".}
proc mm_cvtepi32_ps*(a: M128i): M128 {.importc: "_mm_cvtepi32_ps", header: "immintrin.h".}
proc mm_cvttps_epi32*(a: M128): M128i {.importc: "_mm_cvttps_epi32", header: "immintrin.h".}
proc mm_cvtps_epi32*(a: M128): M128i {.importc: "_mm_cvtps_epi32", header: "immintrin.h".}
proc mm_add_ps*(a: M128, b: M128): M128 {.importc: "_mm_add_ps", header: "immintrin.h".}
proc mm_sub_ps*(a: M128, b: M128): M128 {.importc: "_mm_sub_ps", header: "immintrin.h".}
proc mm_mul_ps*(a: M128, b: M128): M128 {.importc: "_mm_mul_ps", header: "immintrin.h".}
proc mm_div_ps*(a: M128, b: M128): M128 {.importc: "_mm_div_ps", header: "immintrin.h".}
proc mm_min_ps*(a: M128, b: M128): M128 {.importc: "_mm_min_ps", header: "immintrin.h".}
proc mm_max_ps*(a: M128, b: M128): M128 {.importc: "_mm_max_ps", header: "immintrin.h".}
proc mm_and_ps*(a: M128, b: M128): M128 {.importc: "_mm_and_ps", header: "immintrin.h".}
proc mm_or_ps*(a: M128, b: M128): M128 {.importc: "_mm_or_ps", header: "immintrin.h".}
proc mm_xor_ps*(a: M128, b: M128): M128 {.importc: "_mm_xor_ps", header: "immintrin.h".}
proc mm_andnot_ps*(a: M128, b: M128): M128 {.importc: "_mm_andnot_ps", header: "immintrin.h".}
proc mm_fmadd_ps*(a: M128, b: M128, c: M128): M128 {.importc: "_mm_fmadd_ps", header: "immintrin.h".}
proc mm_fmsub_ps*(a: M128, b: M128, c: M128): M128 {.importc: "_mm_fmsub_ps", header: "immintrin.h".}
proc mm_fnmadd_ps*(a: M128, b: M128, c: M128): M128 {.importc: "_mm_fnmadd_ps", header: "immintrin.h".}
proc mm_sqrt_ps*(a: M128): M128 {.importc: "_mm_sqrt_ps", header: "immintrin.h".}
proc mm_rcp_ps*(a: M128): M128 {.importc: "_mm_rcp_ps", header: "immintrin.h".}
proc mm_blendv_ps*(a: M128, b: M128, c: M128): M128 {.importc: "_mm_blendv_ps", header: "immintrin.h".}
proc mm_testz_si128*(a: M128i, b: M128i): cint {.importc: "_mm_testz_si128", header: "immintrin.h".}
proc mm_broadcastb_epi8*(a: M128i): M128i {.importc: "_mm_broadcastb_epi8", header: "immintrin.h".}
proc mm_broadcastw_epi16*(a: M128i): M128i {.importc: "_mm_broadcastw_epi16", header: "immintrin.h".}
proc mm_broadcastd_epi32*(a: M128i): M128i {.importc: "_mm_broadcastd_epi32", header: "immintrin.h".}
proc mm_broadcastq_epi64*(a: M128i): M128i {.importc: "_mm_broadcastq_epi64", header: "immintrin.h".}

# --- cruzando lanes e conversões de tipo ---
proc mm256_cmp_psRaw(a: M256, b: M256, imm: cint): M256 {.importc: "_mm256_cmp_ps", header: "immintrin.h".}
template mm256_cmp_ps*(a: M256, b: M256, imm: static[int]): M256 =
  mm256_cmp_psRaw(a, b, cint(imm))
proc mm_cmp_psRaw(a: M128, b: M128, imm: cint): M128 {.importc: "_mm_cmp_ps", header: "immintrin.h".}
template mm_cmp_ps*(a: M128, b: M128, imm: static[int]): M128 =
  mm_cmp_psRaw(a, b, cint(imm))
proc mm256_permute2x128_si256Raw(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_permute2x128_si256", header: "immintrin.h".}
template mm256_permute2x128_si256*(a: M256i, b: M256i, imm: static[int]): M256i =
  mm256_permute2x128_si256Raw(a, b, cint(imm))
proc mm256_permute4x64_epi64Raw(a: M256i, imm: cint): M256i {.importc: "_mm256_permute4x64_epi64", header: "immintrin.h".}
template mm256_permute4x64_epi64*(a: M256i, imm: static[int]): M256i =
  mm256_permute4x64_epi64Raw(a, cint(imm))
proc mm256_permutevar8x32_epi32*(a: M256i, b: M256i): M256i {.importc: "_mm256_permutevar8x32_epi32", header: "immintrin.h".}
proc mm256_permutevar8x32_ps*(a: M256, b: M256i): M256 {.importc: "_mm256_permutevar8x32_ps", header: "immintrin.h".}
proc mm256_castsi256_ps*(a: M256i): M256 {.importc: "_mm256_castsi256_ps", header: "immintrin.h".}
proc mm256_castps_si256*(a: M256): M256i {.importc: "_mm256_castps_si256", header: "immintrin.h".}
proc mm_castsi128_ps*(a: M128i): M128 {.importc: "_mm_castsi128_ps", header: "immintrin.h".}
proc mm_castps_si128*(a: M128): M128i {.importc: "_mm_castps_si128", header: "immintrin.h".}
proc mm256_castsi256_si128*(a: M256i): M128i {.importc: "_mm256_castsi256_si128", header: "immintrin.h".}
proc mm256_castsi128_si256*(a: M128i): M256i {.importc: "_mm256_castsi128_si256", header: "immintrin.h".}
proc mm256_castps256_ps128*(a: M256): M128 {.importc: "_mm256_castps256_ps128", header: "immintrin.h".}
proc mm256_castps128_ps256*(a: M128): M256 {.importc: "_mm256_castps128_ps256", header: "immintrin.h".}
proc mm256_extracti128_si256Raw(a: M256i, imm: cint): M128i {.importc: "_mm256_extracti128_si256", header: "immintrin.h".}
template mm256_extracti128_si256*(a: M256i, imm: static[int]): M128i =
  mm256_extracti128_si256Raw(a, cint(imm))
proc mm256_inserti128_si256Raw(a: M256i, b: M128i, imm: cint): M256i {.importc: "_mm256_inserti128_si256", header: "immintrin.h".}
template mm256_inserti128_si256*(a: M256i, b: M128i, imm: static[int]): M256i =
  mm256_inserti128_si256Raw(a, b, cint(imm))
proc mm256_extractf128_psRaw(a: M256, imm: cint): M128 {.importc: "_mm256_extractf128_ps", header: "immintrin.h".}
template mm256_extractf128_ps*(a: M256, imm: static[int]): M128 =
  mm256_extractf128_psRaw(a, cint(imm))
proc mm256_broadcastsi128_si256*(a: M128i): M256i {.importc: "_mm256_broadcastsi128_si256", header: "immintrin.h".}
proc mm_cvtsi32_si128*(a: cint): M128i {.importc: "_mm_cvtsi32_si128", header: "immintrin.h".}
proc mm_cvtsi64_si128*(a: int64): M128i {.importc: "_mm_cvtsi64_si128", header: "immintrin.h".}
proc mm_cvtsi128_si32*(a: M128i): cint {.importc: "_mm_cvtsi128_si32", header: "immintrin.h".}
proc mm_cvtsi128_si64*(a: M128i): int64 {.importc: "_mm_cvtsi128_si64", header: "immintrin.h".}
proc mm_loadl_epi64*(a: pointer): M128i {.importc: "_mm_loadl_epi64", header: "immintrin.h".}
proc mm_storel_epi64*(a: pointer, b: M128i) {.importc: "_mm_storel_epi64", header: "immintrin.h".}
proc mm_loadu_si32*(a: pointer): M128i {.importc: "_mm_loadu_si32", header: "immintrin.h".}
proc mm_loadu_si64*(a: pointer): M128i {.importc: "_mm_loadu_si64", header: "immintrin.h".}
proc mm_extract_epi8Raw(a: M128i, imm: cint): cint {.importc: "_mm_extract_epi8", header: "immintrin.h".}
template mm_extract_epi8*(a: M128i, imm: static[int]): cint =
  mm_extract_epi8Raw(a, cint(imm))
proc mm_extract_epi16Raw(a: M128i, imm: cint): cint {.importc: "_mm_extract_epi16", header: "immintrin.h".}
template mm_extract_epi16*(a: M128i, imm: static[int]): cint =
  mm_extract_epi16Raw(a, cint(imm))
proc mm_extract_epi32Raw(a: M128i, imm: cint): cint {.importc: "_mm_extract_epi32", header: "immintrin.h".}
template mm_extract_epi32*(a: M128i, imm: static[int]): cint =
  mm_extract_epi32Raw(a, cint(imm))
proc mm_insert_epi8Raw(a: M128i, b: cint, imm: cint): M128i {.importc: "_mm_insert_epi8", header: "immintrin.h".}
template mm_insert_epi8*(a: M128i, b: cint, imm: static[int]): M128i =
  mm_insert_epi8Raw(a, b, cint(imm))
proc mm_insert_epi16Raw(a: M128i, b: cint, imm: cint): M128i {.importc: "_mm_insert_epi16", header: "immintrin.h".}
template mm_insert_epi16*(a: M128i, b: cint, imm: static[int]): M128i =
  mm_insert_epi16Raw(a, b, cint(imm))
proc mm_insert_epi32Raw(a: M128i, b: cint, imm: cint): M128i {.importc: "_mm_insert_epi32", header: "immintrin.h".}
template mm_insert_epi32*(a: M128i, b: cint, imm: static[int]): M128i =
  mm_insert_epi32Raw(a, b, cint(imm))
proc mm256_zeroupper*() {.importc: "_mm256_zeroupper", header: "immintrin.h".}
