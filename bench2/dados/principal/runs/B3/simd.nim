## Bindings AVX2/SSE (Nim 1.6, GCC). Custo zero: importc direto ou template.
## Nomes = nomes C sem o "_" inicial: _mm256_add_epi8 -> mm256_add_epi8.
## Imediatos sao `static int`: aceitam literal, const e parametro static de template.
## Atencao:
##  - proc propria que retorne vetor: use {.inline, noinit.}.
##  - cmpgt e sempre com sinal; set*_epi8/16 recebem cint (truncado em C).
##  - pack*/unpack*/shuffle_epi8/alignr/slli_si256 de 256 bits operam por lane de 128.

{.passC: "-mavx2".}

const H = "<immintrin.h>"

type
  M128i* {.importc: "__m128i", header: H, bycopy, incompleteStruct.} = object
  M256i* {.importc: "__m256i", header: H, bycopy, incompleteStruct.} = object
  M256* {.importc: "__m256", header: H, bycopy, incompleteStruct.} = object

{.pragma: x, importc: "_$1", header: H, nodecl.}


# ---- M256i: memoria e constantes
proc mm256_loadu_si256*(p: pointer): M256i {.x.}
proc mm256_storeu_si256*(p: pointer, a: M256i) {.x.}
proc mm256_setzero_si256*(): M256i {.x.}
proc mm256_set1_epi8*(a: cint): M256i {.x.}
proc mm256_set1_epi16*(a: cint): M256i {.x.}
proc mm256_set1_epi32*(a: cint): M256i {.x.}
proc mm256_set1_epi64x*(a: clonglong): M256i {.x.}
proc mm256_set_epi8*(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19, a20, a21, a22, a23, a24, a25, a26, a27, a28, a29, a30, a31: cint): M256i {.x.}
proc mm256_setr_epi8*(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15, a16, a17, a18, a19, a20, a21, a22, a23, a24, a25, a26, a27, a28, a29, a30, a31: cint): M256i {.x.}
proc mm256_set_epi32*(a0, a1, a2, a3, a4, a5, a6, a7: cint): M256i {.x.}
proc mm256_setr_epi32*(a0, a1, a2, a3, a4, a5, a6, a7: cint): M256i {.x.}

# ---- M256i: logica, aritmetica, comparacao
proc mm256_and_si256*(a, b: M256i): M256i {.x.}
proc mm256_or_si256*(a, b: M256i): M256i {.x.}
proc mm256_xor_si256*(a, b: M256i): M256i {.x.}
proc mm256_andnot_si256*(a, b: M256i): M256i {.x.}
proc mm256_add_epi8*(a, b: M256i): M256i {.x.}
proc mm256_add_epi16*(a, b: M256i): M256i {.x.}
proc mm256_add_epi32*(a, b: M256i): M256i {.x.}
proc mm256_add_epi64*(a, b: M256i): M256i {.x.}
proc mm256_sub_epi8*(a, b: M256i): M256i {.x.}
proc mm256_sub_epi16*(a, b: M256i): M256i {.x.}
proc mm256_sub_epi32*(a, b: M256i): M256i {.x.}
proc mm256_sub_epi64*(a, b: M256i): M256i {.x.}
proc mm256_adds_epi8*(a, b: M256i): M256i {.x.}
proc mm256_adds_epu8*(a, b: M256i): M256i {.x.}
proc mm256_adds_epi16*(a, b: M256i): M256i {.x.}
proc mm256_adds_epu16*(a, b: M256i): M256i {.x.}
proc mm256_subs_epi8*(a, b: M256i): M256i {.x.}
proc mm256_subs_epu8*(a, b: M256i): M256i {.x.}
proc mm256_subs_epi16*(a, b: M256i): M256i {.x.}
proc mm256_subs_epu16*(a, b: M256i): M256i {.x.}
proc mm256_min_epi8*(a, b: M256i): M256i {.x.}
proc mm256_min_epu8*(a, b: M256i): M256i {.x.}
proc mm256_min_epi16*(a, b: M256i): M256i {.x.}
proc mm256_min_epu16*(a, b: M256i): M256i {.x.}
proc mm256_min_epi32*(a, b: M256i): M256i {.x.}
proc mm256_min_epu32*(a, b: M256i): M256i {.x.}
proc mm256_max_epi8*(a, b: M256i): M256i {.x.}
proc mm256_max_epu8*(a, b: M256i): M256i {.x.}
proc mm256_max_epi16*(a, b: M256i): M256i {.x.}
proc mm256_max_epu16*(a, b: M256i): M256i {.x.}
proc mm256_max_epi32*(a, b: M256i): M256i {.x.}
proc mm256_max_epu32*(a, b: M256i): M256i {.x.}
proc mm256_cmpeq_epi8*(a, b: M256i): M256i {.x.}
proc mm256_cmpeq_epi16*(a, b: M256i): M256i {.x.}
proc mm256_cmpeq_epi32*(a, b: M256i): M256i {.x.}
proc mm256_cmpgt_epi8*(a, b: M256i): M256i {.x.}
proc mm256_cmpgt_epi16*(a, b: M256i): M256i {.x.}
proc mm256_cmpgt_epi32*(a, b: M256i): M256i {.x.}
proc mm256_avg_epu8*(a, b: M256i): M256i {.x.}
proc mm256_avg_epu16*(a, b: M256i): M256i {.x.}
proc mm256_mullo_epi16*(a, b: M256i): M256i {.x.}
proc mm256_mullo_epi32*(a, b: M256i): M256i {.x.}
proc mm256_mulhi_epi16*(a, b: M256i): M256i {.x.}
proc mm256_mulhi_epu16*(a, b: M256i): M256i {.x.}
proc mm256_mulhrs_epi16*(a, b: M256i): M256i {.x.}
proc mm256_maddubs_epi16*(a, b: M256i): M256i {.x.}
proc mm256_madd_epi16*(a, b: M256i): M256i {.x.}
proc mm256_sad_epu8*(a, b: M256i): M256i {.x.}
proc mm256_mul_epu32*(a, b: M256i): M256i {.x.}
proc mm256_abs_epi8*(a: M256i): M256i {.x.}
proc mm256_abs_epi16*(a: M256i): M256i {.x.}
proc mm256_abs_epi32*(a: M256i): M256i {.x.}
proc raw_mm256_mpsadbw_epu8(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_mpsadbw_epu8", header: H, nodecl.}
template mm256_mpsadbw_epu8*(a: M256i, b: M256i, imm: static int): M256i = raw_mm256_mpsadbw_epu8(a, b, cint(imm))

# ---- M256i: deslocamentos (imm) e por contagem em M128i
proc raw_mm256_slli_epi16(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_epi16", header: H, nodecl.}
template mm256_slli_epi16*(a: M256i, imm: static int): M256i = raw_mm256_slli_epi16(a, cint(imm))
proc raw_mm256_slli_epi32(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_epi32", header: H, nodecl.}
template mm256_slli_epi32*(a: M256i, imm: static int): M256i = raw_mm256_slli_epi32(a, cint(imm))
proc raw_mm256_slli_epi64(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_epi64", header: H, nodecl.}
template mm256_slli_epi64*(a: M256i, imm: static int): M256i = raw_mm256_slli_epi64(a, cint(imm))
proc raw_mm256_srli_epi16(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_epi16", header: H, nodecl.}
template mm256_srli_epi16*(a: M256i, imm: static int): M256i = raw_mm256_srli_epi16(a, cint(imm))
proc raw_mm256_srli_epi32(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_epi32", header: H, nodecl.}
template mm256_srli_epi32*(a: M256i, imm: static int): M256i = raw_mm256_srli_epi32(a, cint(imm))
proc raw_mm256_srli_epi64(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_epi64", header: H, nodecl.}
template mm256_srli_epi64*(a: M256i, imm: static int): M256i = raw_mm256_srli_epi64(a, cint(imm))
proc raw_mm256_srai_epi16(a: M256i, imm: cint): M256i {.importc: "_mm256_srai_epi16", header: H, nodecl.}
template mm256_srai_epi16*(a: M256i, imm: static int): M256i = raw_mm256_srai_epi16(a, cint(imm))
proc raw_mm256_srai_epi32(a: M256i, imm: cint): M256i {.importc: "_mm256_srai_epi32", header: H, nodecl.}
template mm256_srai_epi32*(a: M256i, imm: static int): M256i = raw_mm256_srai_epi32(a, cint(imm))
proc raw_mm256_slli_si256(a: M256i, imm: cint): M256i {.importc: "_mm256_slli_si256", header: H, nodecl.}
template mm256_slli_si256*(a: M256i, imm: static int): M256i = raw_mm256_slli_si256(a, cint(imm))
proc raw_mm256_srli_si256(a: M256i, imm: cint): M256i {.importc: "_mm256_srli_si256", header: H, nodecl.}
template mm256_srli_si256*(a: M256i, imm: static int): M256i = raw_mm256_srli_si256(a, cint(imm))
proc mm256_sll_epi16*(a: M256i, count: M128i): M256i {.x.}
proc mm256_sll_epi32*(a: M256i, count: M128i): M256i {.x.}
proc mm256_sll_epi64*(a: M256i, count: M128i): M256i {.x.}
proc mm256_srl_epi16*(a: M256i, count: M128i): M256i {.x.}
proc mm256_srl_epi32*(a: M256i, count: M128i): M256i {.x.}
proc mm256_srl_epi64*(a: M256i, count: M128i): M256i {.x.}
proc mm256_sra_epi16*(a: M256i, count: M128i): M256i {.x.}
proc mm256_sra_epi32*(a: M256i, count: M128i): M256i {.x.}

# ---- M256i: embaralhamento, empacotamento, blend, teste
proc raw_mm256_alignr_epi8(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_alignr_epi8", header: H, nodecl.}
template mm256_alignr_epi8*(a: M256i, b: M256i, imm: static int): M256i = raw_mm256_alignr_epi8(a, b, cint(imm))
proc mm256_shuffle_epi8*(a, mask: M256i): M256i {.x.}
proc raw_mm256_shuffle_epi32(a: M256i, imm: cint): M256i {.importc: "_mm256_shuffle_epi32", header: H, nodecl.}
template mm256_shuffle_epi32*(a: M256i, imm: static int): M256i = raw_mm256_shuffle_epi32(a, cint(imm))
proc raw_mm256_shufflelo_epi16(a: M256i, imm: cint): M256i {.importc: "_mm256_shufflelo_epi16", header: H, nodecl.}
template mm256_shufflelo_epi16*(a: M256i, imm: static int): M256i = raw_mm256_shufflelo_epi16(a, cint(imm))
proc raw_mm256_shufflehi_epi16(a: M256i, imm: cint): M256i {.importc: "_mm256_shufflehi_epi16", header: H, nodecl.}
template mm256_shufflehi_epi16*(a: M256i, imm: static int): M256i = raw_mm256_shufflehi_epi16(a, cint(imm))
proc mm256_unpacklo_epi8*(a, b: M256i): M256i {.x.}
proc mm256_unpacklo_epi16*(a, b: M256i): M256i {.x.}
proc mm256_unpacklo_epi32*(a, b: M256i): M256i {.x.}
proc mm256_unpacklo_epi64*(a, b: M256i): M256i {.x.}
proc mm256_unpackhi_epi8*(a, b: M256i): M256i {.x.}
proc mm256_unpackhi_epi16*(a, b: M256i): M256i {.x.}
proc mm256_unpackhi_epi32*(a, b: M256i): M256i {.x.}
proc mm256_unpackhi_epi64*(a, b: M256i): M256i {.x.}
proc mm256_packs_epi16*(a, b: M256i): M256i {.x.}
proc mm256_packs_epi32*(a, b: M256i): M256i {.x.}
proc mm256_packus_epi16*(a, b: M256i): M256i {.x.}
proc mm256_packus_epi32*(a, b: M256i): M256i {.x.}
proc mm256_blendv_epi8*(a, b, mask: M256i): M256i {.x.}
proc raw_mm256_blend_epi16(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_blend_epi16", header: H, nodecl.}
template mm256_blend_epi16*(a: M256i, b: M256i, imm: static int): M256i = raw_mm256_blend_epi16(a, b, cint(imm))
proc raw_mm256_blend_epi32(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_blend_epi32", header: H, nodecl.}
template mm256_blend_epi32*(a: M256i, b: M256i, imm: static int): M256i = raw_mm256_blend_epi32(a, b, cint(imm))
proc mm256_movemask_epi8*(a: M256i): int32 {.x.}
proc mm256_testz_si256*(a, b: M256i): cint {.x.}
proc mm256_broadcastb_epi8*(a: M128i): M256i {.x.}
proc mm256_broadcastw_epi16*(a: M128i): M256i {.x.}
proc mm256_broadcastd_epi32*(a: M128i): M256i {.x.}
proc mm256_broadcastq_epi64*(a: M128i): M256i {.x.}
proc mm256_cvtepu8_epi16*(a: M128i): M256i {.x.}
proc mm256_cvtepu8_epi32*(a: M128i): M256i {.x.}
proc mm256_cvtepi8_epi16*(a: M128i): M256i {.x.}
proc mm256_cvtepi8_epi32*(a: M128i): M256i {.x.}
proc mm256_cvtepi16_epi32*(a: M128i): M256i {.x.}
proc mm256_cvtepu16_epi32*(a: M128i): M256i {.x.}
proc raw_mm256_i32gather_epi32(base: pointer, vindex: M256i, scale: cint): M256i {.importc: "_mm256_i32gather_epi32", header: H, nodecl.}
template mm256_i32gather_epi32*(base: pointer, vindex: M256i, scale: static int): M256i = raw_mm256_i32gather_epi32(base, vindex, cint(scale))

# ---- M128i: memoria e constantes
proc mm_loadu_si128*(p: pointer): M128i {.x.}
proc mm_storeu_si128*(p: pointer, a: M128i) {.x.}
proc mm_setzero_si128*(): M128i {.x.}
proc mm_set1_epi8*(a: cint): M128i {.x.}
proc mm_set1_epi16*(a: cint): M128i {.x.}
proc mm_set1_epi32*(a: cint): M128i {.x.}
proc mm_set1_epi64x*(a: clonglong): M128i {.x.}
proc mm_set_epi8*(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15: cint): M128i {.x.}
proc mm_setr_epi8*(a0, a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, a12, a13, a14, a15: cint): M128i {.x.}
proc mm_set_epi32*(a0, a1, a2, a3: cint): M128i {.x.}
proc mm_setr_epi32*(a0, a1, a2, a3: cint): M128i {.x.}

# ---- M128i: logica, aritmetica, comparacao
proc mm_and_si128*(a, b: M128i): M128i {.x.}
proc mm_or_si128*(a, b: M128i): M128i {.x.}
proc mm_xor_si128*(a, b: M128i): M128i {.x.}
proc mm_andnot_si128*(a, b: M128i): M128i {.x.}
proc mm_add_epi8*(a, b: M128i): M128i {.x.}
proc mm_add_epi16*(a, b: M128i): M128i {.x.}
proc mm_add_epi32*(a, b: M128i): M128i {.x.}
proc mm_add_epi64*(a, b: M128i): M128i {.x.}
proc mm_sub_epi8*(a, b: M128i): M128i {.x.}
proc mm_sub_epi16*(a, b: M128i): M128i {.x.}
proc mm_sub_epi32*(a, b: M128i): M128i {.x.}
proc mm_sub_epi64*(a, b: M128i): M128i {.x.}
proc mm_adds_epi8*(a, b: M128i): M128i {.x.}
proc mm_adds_epu8*(a, b: M128i): M128i {.x.}
proc mm_adds_epi16*(a, b: M128i): M128i {.x.}
proc mm_adds_epu16*(a, b: M128i): M128i {.x.}
proc mm_subs_epi8*(a, b: M128i): M128i {.x.}
proc mm_subs_epu8*(a, b: M128i): M128i {.x.}
proc mm_subs_epi16*(a, b: M128i): M128i {.x.}
proc mm_subs_epu16*(a, b: M128i): M128i {.x.}
proc mm_min_epi8*(a, b: M128i): M128i {.x.}
proc mm_min_epu8*(a, b: M128i): M128i {.x.}
proc mm_min_epi16*(a, b: M128i): M128i {.x.}
proc mm_min_epu16*(a, b: M128i): M128i {.x.}
proc mm_min_epi32*(a, b: M128i): M128i {.x.}
proc mm_min_epu32*(a, b: M128i): M128i {.x.}
proc mm_max_epi8*(a, b: M128i): M128i {.x.}
proc mm_max_epu8*(a, b: M128i): M128i {.x.}
proc mm_max_epi16*(a, b: M128i): M128i {.x.}
proc mm_max_epu16*(a, b: M128i): M128i {.x.}
proc mm_max_epi32*(a, b: M128i): M128i {.x.}
proc mm_max_epu32*(a, b: M128i): M128i {.x.}
proc mm_cmpeq_epi8*(a, b: M128i): M128i {.x.}
proc mm_cmpeq_epi16*(a, b: M128i): M128i {.x.}
proc mm_cmpeq_epi32*(a, b: M128i): M128i {.x.}
proc mm_cmpgt_epi8*(a, b: M128i): M128i {.x.}
proc mm_cmpgt_epi16*(a, b: M128i): M128i {.x.}
proc mm_cmpgt_epi32*(a, b: M128i): M128i {.x.}
proc mm_avg_epu8*(a, b: M128i): M128i {.x.}
proc mm_avg_epu16*(a, b: M128i): M128i {.x.}
proc mm_mullo_epi16*(a, b: M128i): M128i {.x.}
proc mm_mullo_epi32*(a, b: M128i): M128i {.x.}
proc mm_mulhi_epi16*(a, b: M128i): M128i {.x.}
proc mm_mulhi_epu16*(a, b: M128i): M128i {.x.}
proc mm_mulhrs_epi16*(a, b: M128i): M128i {.x.}
proc mm_maddubs_epi16*(a, b: M128i): M128i {.x.}
proc mm_madd_epi16*(a, b: M128i): M128i {.x.}
proc mm_sad_epu8*(a, b: M128i): M128i {.x.}
proc mm_mul_epu32*(a, b: M128i): M128i {.x.}
proc mm_abs_epi8*(a: M128i): M128i {.x.}
proc mm_abs_epi16*(a: M128i): M128i {.x.}
proc mm_abs_epi32*(a: M128i): M128i {.x.}
proc raw_mm_mpsadbw_epu8(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_mpsadbw_epu8", header: H, nodecl.}
template mm_mpsadbw_epu8*(a: M128i, b: M128i, imm: static int): M128i = raw_mm_mpsadbw_epu8(a, b, cint(imm))

# ---- M128i: deslocamentos (imm) e por contagem em M128i
proc raw_mm_slli_epi16(a: M128i, imm: cint): M128i {.importc: "_mm_slli_epi16", header: H, nodecl.}
template mm_slli_epi16*(a: M128i, imm: static int): M128i = raw_mm_slli_epi16(a, cint(imm))
proc raw_mm_slli_epi32(a: M128i, imm: cint): M128i {.importc: "_mm_slli_epi32", header: H, nodecl.}
template mm_slli_epi32*(a: M128i, imm: static int): M128i = raw_mm_slli_epi32(a, cint(imm))
proc raw_mm_slli_epi64(a: M128i, imm: cint): M128i {.importc: "_mm_slli_epi64", header: H, nodecl.}
template mm_slli_epi64*(a: M128i, imm: static int): M128i = raw_mm_slli_epi64(a, cint(imm))
proc raw_mm_srli_epi16(a: M128i, imm: cint): M128i {.importc: "_mm_srli_epi16", header: H, nodecl.}
template mm_srli_epi16*(a: M128i, imm: static int): M128i = raw_mm_srli_epi16(a, cint(imm))
proc raw_mm_srli_epi32(a: M128i, imm: cint): M128i {.importc: "_mm_srli_epi32", header: H, nodecl.}
template mm_srli_epi32*(a: M128i, imm: static int): M128i = raw_mm_srli_epi32(a, cint(imm))
proc raw_mm_srli_epi64(a: M128i, imm: cint): M128i {.importc: "_mm_srli_epi64", header: H, nodecl.}
template mm_srli_epi64*(a: M128i, imm: static int): M128i = raw_mm_srli_epi64(a, cint(imm))
proc raw_mm_srai_epi16(a: M128i, imm: cint): M128i {.importc: "_mm_srai_epi16", header: H, nodecl.}
template mm_srai_epi16*(a: M128i, imm: static int): M128i = raw_mm_srai_epi16(a, cint(imm))
proc raw_mm_srai_epi32(a: M128i, imm: cint): M128i {.importc: "_mm_srai_epi32", header: H, nodecl.}
template mm_srai_epi32*(a: M128i, imm: static int): M128i = raw_mm_srai_epi32(a, cint(imm))
proc raw_mm_slli_si128(a: M128i, imm: cint): M128i {.importc: "_mm_slli_si128", header: H, nodecl.}
template mm_slli_si128*(a: M128i, imm: static int): M128i = raw_mm_slli_si128(a, cint(imm))
proc raw_mm_srli_si128(a: M128i, imm: cint): M128i {.importc: "_mm_srli_si128", header: H, nodecl.}
template mm_srli_si128*(a: M128i, imm: static int): M128i = raw_mm_srli_si128(a, cint(imm))
proc mm_sll_epi16*(a: M128i, count: M128i): M128i {.x.}
proc mm_sll_epi32*(a: M128i, count: M128i): M128i {.x.}
proc mm_sll_epi64*(a: M128i, count: M128i): M128i {.x.}
proc mm_srl_epi16*(a: M128i, count: M128i): M128i {.x.}
proc mm_srl_epi32*(a: M128i, count: M128i): M128i {.x.}
proc mm_srl_epi64*(a: M128i, count: M128i): M128i {.x.}
proc mm_sra_epi16*(a: M128i, count: M128i): M128i {.x.}
proc mm_sra_epi32*(a: M128i, count: M128i): M128i {.x.}

# ---- M128i: embaralhamento, empacotamento, blend, teste
proc raw_mm_alignr_epi8(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_alignr_epi8", header: H, nodecl.}
template mm_alignr_epi8*(a: M128i, b: M128i, imm: static int): M128i = raw_mm_alignr_epi8(a, b, cint(imm))
proc mm_shuffle_epi8*(a, mask: M128i): M128i {.x.}
proc raw_mm_shuffle_epi32(a: M128i, imm: cint): M128i {.importc: "_mm_shuffle_epi32", header: H, nodecl.}
template mm_shuffle_epi32*(a: M128i, imm: static int): M128i = raw_mm_shuffle_epi32(a, cint(imm))
proc raw_mm_shufflelo_epi16(a: M128i, imm: cint): M128i {.importc: "_mm_shufflelo_epi16", header: H, nodecl.}
template mm_shufflelo_epi16*(a: M128i, imm: static int): M128i = raw_mm_shufflelo_epi16(a, cint(imm))
proc raw_mm_shufflehi_epi16(a: M128i, imm: cint): M128i {.importc: "_mm_shufflehi_epi16", header: H, nodecl.}
template mm_shufflehi_epi16*(a: M128i, imm: static int): M128i = raw_mm_shufflehi_epi16(a, cint(imm))
proc mm_unpacklo_epi8*(a, b: M128i): M128i {.x.}
proc mm_unpacklo_epi16*(a, b: M128i): M128i {.x.}
proc mm_unpacklo_epi32*(a, b: M128i): M128i {.x.}
proc mm_unpacklo_epi64*(a, b: M128i): M128i {.x.}
proc mm_unpackhi_epi8*(a, b: M128i): M128i {.x.}
proc mm_unpackhi_epi16*(a, b: M128i): M128i {.x.}
proc mm_unpackhi_epi32*(a, b: M128i): M128i {.x.}
proc mm_unpackhi_epi64*(a, b: M128i): M128i {.x.}
proc mm_packs_epi16*(a, b: M128i): M128i {.x.}
proc mm_packs_epi32*(a, b: M128i): M128i {.x.}
proc mm_packus_epi16*(a, b: M128i): M128i {.x.}
proc mm_packus_epi32*(a, b: M128i): M128i {.x.}
proc mm_blendv_epi8*(a, b, mask: M128i): M128i {.x.}
proc raw_mm_blend_epi16(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_blend_epi16", header: H, nodecl.}
template mm_blend_epi16*(a: M128i, b: M128i, imm: static int): M128i = raw_mm_blend_epi16(a, b, cint(imm))
proc raw_mm_blend_epi32(a: M128i, b: M128i, imm: cint): M128i {.importc: "_mm_blend_epi32", header: H, nodecl.}
template mm_blend_epi32*(a: M128i, b: M128i, imm: static int): M128i = raw_mm_blend_epi32(a, b, cint(imm))
proc mm_movemask_epi8*(a: M128i): int32 {.x.}
proc mm_testz_si128*(a, b: M128i): cint {.x.}
proc mm_broadcastb_epi8*(a: M128i): M128i {.x.}
proc mm_broadcastw_epi16*(a: M128i): M128i {.x.}
proc mm_broadcastd_epi32*(a: M128i): M128i {.x.}
proc mm_broadcastq_epi64*(a: M128i): M128i {.x.}
proc mm_cvtepu8_epi16*(a: M128i): M128i {.x.}
proc mm_cvtepu8_epi32*(a: M128i): M128i {.x.}
proc mm_cvtepi8_epi16*(a: M128i): M128i {.x.}
proc mm_cvtepi8_epi32*(a: M128i): M128i {.x.}
proc mm_cvtepi16_epi32*(a: M128i): M128i {.x.}
proc mm_cvtepu16_epi32*(a: M128i): M128i {.x.}
proc raw_mm_i32gather_epi32(base: pointer, vindex: M128i, scale: cint): M128i {.importc: "_mm_i32gather_epi32", header: H, nodecl.}
template mm_i32gather_epi32*(base: pointer, vindex: M128i, scale: static int): M128i = raw_mm_i32gather_epi32(base, vindex, cint(scale))

# ---- cruzando lanes (AVX2)
proc raw_mm256_permute4x64_epi64(a: M256i, imm: cint): M256i {.importc: "_mm256_permute4x64_epi64", header: H, nodecl.}
template mm256_permute4x64_epi64*(a: M256i, imm: static int): M256i = raw_mm256_permute4x64_epi64(a, cint(imm))
proc raw_mm256_permute2x128_si256(a: M256i, b: M256i, imm: cint): M256i {.importc: "_mm256_permute2x128_si256", header: H, nodecl.}
template mm256_permute2x128_si256*(a: M256i, b: M256i, imm: static int): M256i = raw_mm256_permute2x128_si256(a, b, cint(imm))
proc mm256_permutevar8x32_epi32*(a, idx: M256i): M256i {.x.}
proc raw_mm256_inserti128_si256(a: M256i, b: M128i, imm: cint): M256i {.importc: "_mm256_inserti128_si256", header: H, nodecl.}
template mm256_inserti128_si256*(a: M256i, b: M128i, imm: static int): M256i = raw_mm256_inserti128_si256(a, b, cint(imm))
proc raw_mm256_extracti128_si256(a: M256i, imm: cint): M128i {.importc: "_mm256_extracti128_si256", header: H, nodecl.}
template mm256_extracti128_si256*(a: M256i, imm: static int): M128i = raw_mm256_extracti128_si256(a, cint(imm))
proc mm256_broadcastsi128_si256*(a: M128i): M256i {.x.}
proc mm256_castsi256_si128*(a: M256i): M128i {.x.}
proc mm256_castsi128_si256*(a: M128i): M256i {.x.}
proc mm256_set_m128i*(hi, lo: M128i): M256i {.x.}

# ---- escalar <-> vetor
proc mm_cvtsi32_si128*(a: cint): M128i {.x.}
proc mm_cvtsi64_si128*(a: clonglong): M128i {.x.}
proc mm_cvtsi128_si32*(a: M128i): int32 {.x.}
proc mm_cvtsi128_si64*(a: M128i): int64 {.x.}
proc mm_loadl_epi64*(p: pointer): M128i {.x.}
proc mm_storel_epi64*(p: pointer, a: M128i) {.x.}
proc mm_loadu_si32*(p: pointer): M128i {.x.}
proc raw_mm_extract_epi8(a: M128i, imm: cint): cint {.importc: "_mm_extract_epi8", header: H, nodecl.}
template mm_extract_epi8*(a: M128i, imm: static int): cint = raw_mm_extract_epi8(a, cint(imm))
proc raw_mm_extract_epi16(a: M128i, imm: cint): cint {.importc: "_mm_extract_epi16", header: H, nodecl.}
template mm_extract_epi16*(a: M128i, imm: static int): cint = raw_mm_extract_epi16(a, cint(imm))
proc raw_mm_extract_epi32(a: M128i, imm: cint): cint {.importc: "_mm_extract_epi32", header: H, nodecl.}
template mm_extract_epi32*(a: M128i, imm: static int): cint = raw_mm_extract_epi32(a, cint(imm))

# ---- float
proc mm256_set1_ps*(a: cfloat): M256 {.x.}
proc mm256_setzero_ps*(): M256 {.x.}
proc mm256_loadu_ps*(p: pointer): M256 {.x.}
proc mm256_storeu_ps*(p: pointer, a: M256) {.x.}
proc mm256_add_ps*(a, b: M256): M256 {.x.}
proc mm256_sub_ps*(a, b: M256): M256 {.x.}
proc mm256_mul_ps*(a, b: M256): M256 {.x.}
proc mm256_div_ps*(a, b: M256): M256 {.x.}
proc mm256_min_ps*(a, b: M256): M256 {.x.}
proc mm256_max_ps*(a, b: M256): M256 {.x.}
proc mm256_sqrt_ps*(a: M256): M256 {.x.}
proc mm256_cvtepi32_ps*(a: M256i): M256 {.x.}
proc mm256_cvttps_epi32*(a: M256): M256i {.x.}
proc mm256_cvtps_epi32*(a: M256): M256i {.x.}
proc mm256_castsi256_ps*(a: M256i): M256 {.x.}
proc mm256_castps_si256*(a: M256): M256i {.x.}

proc mm256_zeroupper*() {.x.}

# ---- ponteiros (offset em bytes)
type Bytes* = ptr UncheckedArray[uint8]

template bytes*(p: pointer): Bytes = cast[Bytes](p)
template `+!`*(p: Bytes, off: int): Bytes = cast[Bytes](cast[int](p) +% off)
template `-!`*(p: Bytes, off: int): Bytes = cast[Bytes](cast[int](p) -% off)
template `+!`*(p: pointer, off: int): pointer = cast[pointer](cast[int](p) +% off)
template `-!`*(p: pointer, off: int): pointer = cast[pointer](cast[int](p) -% off)
