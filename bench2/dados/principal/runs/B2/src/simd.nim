## AVX2/SSE intrinsics (GCC immintrin.h) for Nim. main.nim compiles with -mavx2.
##
## Names: the C name without `_mm256_` (add_epi16, shuffle_epi8, ...). 128-bit
## versions are `mm_` + the C name without `_mm_` (mm_add_epi16). Exceptions:
## loadu/storeu/load/store (and mm_ forms) drop the `_si256`/`_si128` suffix.
## Immediates are `static int` and must be compile-time constants.
##
## Usage pattern that yields clean code (vectors stay in registers):
##
##   proc kernel(src, dst: ptr uint8; n: int) =   # plain Nim proc, pointers + ints
##     let k = set1_epi8(3)                       # constants: `let` before the loop
##     var acc = setzero()                        # accumulators: initialised `var`
##     var i = 0
##     while i < n:                               # `while`, or `for` over ints
##       let a = loadu(src + i)                   # temporaries: `let` inside loop
##       storeu(dst + i, adds_epu8(a, k))
##       i += 32
##
## * Do not declare a bare `var v: M256i` (Nim zeroes it, maybe via memset):
##   use `uninit(v, M256i)` or `var v {.noinit.}: M256i`.
## * Helpers that take/return vectors: use `template` (or `{.inline.}` proc with
##   `{.noinit.}`); avoid tuples, seqs, and vectors inside Nim objects.
## * Arrays of vectors: `var a {.noinit.}: array[N, M256i]` does not work (Nim
##   does not know sizeof); use separate variables or load/store through memory.
## * Rows from the arena are only 32-byte aligned if the stride is a multiple of
##   32; otherwise use loadu/storeu.

{.push header: "<immintrin.h>".}
type
  M256i* {.importc: "__m256i", bycopy.} = object
  M128i* {.importc: "__m128i", bycopy.} = object
  M256* {.importc: "__m256", bycopy.} = object
  M128* {.importc: "__m128", bycopy.} = object
{.pop.}

template uninit*(name: untyped; T: typedesc) =
  ## `uninit(v, M256i)` declares `var v: M256i` without zeroing.
  var name {.noinit.}: T

template `+`*(p: ptr uint8; n: int): ptr uint8 =
  cast[ptr uint8](cast[uint](p) + cast[uint](n))
template `+`*(p: pointer; n: int): pointer =
  cast[pointer](cast[uint](p) + cast[uint](n))

{.push header: "<immintrin.h>", nodecl.}


# ---- 256-bit integer ----
proc loadu*(a: pointer): M256i {.importc: "_mm256_loadu_si256".}
proc load*(a: pointer): M256i {.importc: "_mm256_load_si256".}
proc storeu*(a: pointer; b: M256i) {.importc: "_mm256_storeu_si256".}
proc store*(a: pointer; b: M256i) {.importc: "_mm256_store_si256".}
proc setzero*(): M256i {.importc: "_mm256_setzero_si256".}
proc setzero_si256*(): M256i {.importc: "_mm256_setzero_si256".}
proc set1_epi8*(a: int8): M256i {.importc: "_mm256_set1_epi8".}
proc set1_epi16*(a: int16): M256i {.importc: "_mm256_set1_epi16".}
proc set1_epi32*(a: int32): M256i {.importc: "_mm256_set1_epi32".}
proc set1_epi64x*(a: int64): M256i {.importc: "_mm256_set1_epi64x".}
proc set_epi8*(e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e12, e13, e14, e15, e16, e17, e18, e19, e20, e21, e22, e23, e24, e25, e26, e27, e28, e29, e30, e31: int8): M256i {.importc: "_mm256_set_epi8".}
proc setr_epi8*(e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e12, e13, e14, e15, e16, e17, e18, e19, e20, e21, e22, e23, e24, e25, e26, e27, e28, e29, e30, e31: int8): M256i {.importc: "_mm256_setr_epi8".}
proc set_epi16*(e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e12, e13, e14, e15: int16): M256i {.importc: "_mm256_set_epi16".}
proc setr_epi16*(e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e12, e13, e14, e15: int16): M256i {.importc: "_mm256_setr_epi16".}
proc set_epi32*(e0, e1, e2, e3, e4, e5, e6, e7: int32): M256i {.importc: "_mm256_set_epi32".}
proc setr_epi32*(e0, e1, e2, e3, e4, e5, e6, e7: int32): M256i {.importc: "_mm256_setr_epi32".}
proc add_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_add_epi8".}
proc add_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_add_epi16".}
proc add_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_add_epi32".}
proc add_epi64*(a: M256i; b: M256i): M256i {.importc: "_mm256_add_epi64".}
proc sub_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_sub_epi8".}
proc sub_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_sub_epi16".}
proc sub_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_sub_epi32".}
proc sub_epi64*(a: M256i; b: M256i): M256i {.importc: "_mm256_sub_epi64".}
proc adds_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_adds_epi8".}
proc adds_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_adds_epi16".}
proc adds_epu8*(a: M256i; b: M256i): M256i {.importc: "_mm256_adds_epu8".}
proc adds_epu16*(a: M256i; b: M256i): M256i {.importc: "_mm256_adds_epu16".}
proc subs_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_subs_epi8".}
proc subs_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_subs_epi16".}
proc subs_epu8*(a: M256i; b: M256i): M256i {.importc: "_mm256_subs_epu8".}
proc subs_epu16*(a: M256i; b: M256i): M256i {.importc: "_mm256_subs_epu16".}
proc min_epu8*(a: M256i; b: M256i): M256i {.importc: "_mm256_min_epu8".}
proc min_epu16*(a: M256i; b: M256i): M256i {.importc: "_mm256_min_epu16".}
proc min_epu32*(a: M256i; b: M256i): M256i {.importc: "_mm256_min_epu32".}
proc min_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_min_epi8".}
proc min_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_min_epi16".}
proc min_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_min_epi32".}
proc max_epu8*(a: M256i; b: M256i): M256i {.importc: "_mm256_max_epu8".}
proc max_epu16*(a: M256i; b: M256i): M256i {.importc: "_mm256_max_epu16".}
proc max_epu32*(a: M256i; b: M256i): M256i {.importc: "_mm256_max_epu32".}
proc max_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_max_epi8".}
proc max_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_max_epi16".}
proc max_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_max_epi32".}
proc avg_epu8*(a: M256i; b: M256i): M256i {.importc: "_mm256_avg_epu8".}
proc avg_epu16*(a: M256i; b: M256i): M256i {.importc: "_mm256_avg_epu16".}
proc sad_epu8*(a: M256i; b: M256i): M256i {.importc: "_mm256_sad_epu8".}
proc cmpeq_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_cmpeq_epi8".}
proc cmpeq_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_cmpeq_epi16".}
proc cmpeq_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_cmpeq_epi32".}
proc cmpgt_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_cmpgt_epi8".}
proc cmpgt_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_cmpgt_epi16".}
proc cmpgt_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_cmpgt_epi32".}
proc and_si256*(a: M256i; b: M256i): M256i {.importc: "_mm256_and_si256".}
proc or_si256*(a: M256i; b: M256i): M256i {.importc: "_mm256_or_si256".}
proc xor_si256*(a: M256i; b: M256i): M256i {.importc: "_mm256_xor_si256".}
proc andnot_si256*(a: M256i; b: M256i): M256i {.importc: "_mm256_andnot_si256".}
proc blendv_epi8*(a: M256i; b: M256i; c: M256i): M256i {.importc: "_mm256_blendv_epi8".}
proc blend_epi16C(a: M256i; b: M256i; k: cint): M256i {.importc: "_mm256_blend_epi16".}
template blend_epi16*(a: M256i; b: M256i; imm: static int): M256i =
  blend_epi16C(a, b, static(cint(imm)))
proc blend_epi32C(a: M256i; b: M256i; k: cint): M256i {.importc: "_mm256_blend_epi32".}
template blend_epi32*(a: M256i; b: M256i; imm: static int): M256i =
  blend_epi32C(a, b, static(cint(imm)))
proc maddubs_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_maddubs_epi16".}
proc madd_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_madd_epi16".}
proc mulhi_epu16*(a: M256i; b: M256i): M256i {.importc: "_mm256_mulhi_epu16".}
proc mulhi_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_mulhi_epi16".}
proc mulhrs_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_mulhrs_epi16".}
proc mullo_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_mullo_epi16".}
proc mullo_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_mullo_epi32".}
proc mul_epu32*(a: M256i; b: M256i): M256i {.importc: "_mm256_mul_epu32".}
proc mul_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_mul_epi32".}
proc hadd_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_hadd_epi16".}
proc hadd_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_hadd_epi32".}
proc sign_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_sign_epi8".}
proc sign_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_sign_epi16".}
proc sign_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_sign_epi32".}
proc abs_epi8*(a: M256i): M256i {.importc: "_mm256_abs_epi8".}
proc abs_epi16*(a: M256i): M256i {.importc: "_mm256_abs_epi16".}
proc abs_epi32*(a: M256i): M256i {.importc: "_mm256_abs_epi32".}
proc slli_epi16C(a: M256i; k: cint): M256i {.importc: "_mm256_slli_epi16".}
template slli_epi16*(a: M256i; imm: static int): M256i =
  slli_epi16C(a, static(cint(imm)))
proc slli_epi32C(a: M256i; k: cint): M256i {.importc: "_mm256_slli_epi32".}
template slli_epi32*(a: M256i; imm: static int): M256i =
  slli_epi32C(a, static(cint(imm)))
proc slli_epi64C(a: M256i; k: cint): M256i {.importc: "_mm256_slli_epi64".}
template slli_epi64*(a: M256i; imm: static int): M256i =
  slli_epi64C(a, static(cint(imm)))
proc srli_epi16C(a: M256i; k: cint): M256i {.importc: "_mm256_srli_epi16".}
template srli_epi16*(a: M256i; imm: static int): M256i =
  srli_epi16C(a, static(cint(imm)))
proc srli_epi32C(a: M256i; k: cint): M256i {.importc: "_mm256_srli_epi32".}
template srli_epi32*(a: M256i; imm: static int): M256i =
  srli_epi32C(a, static(cint(imm)))
proc srli_epi64C(a: M256i; k: cint): M256i {.importc: "_mm256_srli_epi64".}
template srli_epi64*(a: M256i; imm: static int): M256i =
  srli_epi64C(a, static(cint(imm)))
proc srai_epi16C(a: M256i; k: cint): M256i {.importc: "_mm256_srai_epi16".}
template srai_epi16*(a: M256i; imm: static int): M256i =
  srai_epi16C(a, static(cint(imm)))
proc srai_epi32C(a: M256i; k: cint): M256i {.importc: "_mm256_srai_epi32".}
template srai_epi32*(a: M256i; imm: static int): M256i =
  srai_epi32C(a, static(cint(imm)))
proc slli_si256C(a: M256i; k: cint): M256i {.importc: "_mm256_slli_si256".}
template slli_si256*(a: M256i; imm: static int): M256i =
  slli_si256C(a, static(cint(imm)))
proc srli_si256C(a: M256i; k: cint): M256i {.importc: "_mm256_srli_si256".}
template srli_si256*(a: M256i; imm: static int): M256i =
  srli_si256C(a, static(cint(imm)))
proc sll_epi16*(a: M256i; b: M128i): M256i {.importc: "_mm256_sll_epi16".}
proc sll_epi32*(a: M256i; b: M128i): M256i {.importc: "_mm256_sll_epi32".}
proc sll_epi64*(a: M256i; b: M128i): M256i {.importc: "_mm256_sll_epi64".}
proc srl_epi16*(a: M256i; b: M128i): M256i {.importc: "_mm256_srl_epi16".}
proc srl_epi32*(a: M256i; b: M128i): M256i {.importc: "_mm256_srl_epi32".}
proc srl_epi64*(a: M256i; b: M128i): M256i {.importc: "_mm256_srl_epi64".}
proc sra_epi16*(a: M256i; b: M128i): M256i {.importc: "_mm256_sra_epi16".}
proc sra_epi32*(a: M256i; b: M128i): M256i {.importc: "_mm256_sra_epi32".}
proc sllv_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_sllv_epi32".}
proc sllv_epi64*(a: M256i; b: M256i): M256i {.importc: "_mm256_sllv_epi64".}
proc srlv_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_srlv_epi32".}
proc srlv_epi64*(a: M256i; b: M256i): M256i {.importc: "_mm256_srlv_epi64".}
proc srav_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_srav_epi32".}
proc alignr_epi8C(a: M256i; b: M256i; k: cint): M256i {.importc: "_mm256_alignr_epi8".}
template alignr_epi8*(a: M256i; b: M256i; imm: static int): M256i =
  alignr_epi8C(a, b, static(cint(imm)))
proc shuffle_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_shuffle_epi8".}
proc shuffle_epi32C(a: M256i; k: cint): M256i {.importc: "_mm256_shuffle_epi32".}
template shuffle_epi32*(a: M256i; imm: static int): M256i =
  shuffle_epi32C(a, static(cint(imm)))
proc shufflelo_epi16C(a: M256i; k: cint): M256i {.importc: "_mm256_shufflelo_epi16".}
template shufflelo_epi16*(a: M256i; imm: static int): M256i =
  shufflelo_epi16C(a, static(cint(imm)))
proc shufflehi_epi16C(a: M256i; k: cint): M256i {.importc: "_mm256_shufflehi_epi16".}
template shufflehi_epi16*(a: M256i; imm: static int): M256i =
  shufflehi_epi16C(a, static(cint(imm)))
proc unpacklo_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpacklo_epi8".}
proc unpacklo_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpacklo_epi16".}
proc unpacklo_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpacklo_epi32".}
proc unpacklo_epi64*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpacklo_epi64".}
proc unpackhi_epi8*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpackhi_epi8".}
proc unpackhi_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpackhi_epi16".}
proc unpackhi_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpackhi_epi32".}
proc unpackhi_epi64*(a: M256i; b: M256i): M256i {.importc: "_mm256_unpackhi_epi64".}
proc packus_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_packus_epi16".}
proc packus_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_packus_epi32".}
proc packs_epi16*(a: M256i; b: M256i): M256i {.importc: "_mm256_packs_epi16".}
proc packs_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_packs_epi32".}
proc movemask_epi8*(a: M256i): cint {.importc: "_mm256_movemask_epi8".}
proc testz_si256*(a: M256i; b: M256i): cint {.importc: "_mm256_testz_si256".}
proc testz*(a: M256i; b: M256i): cint {.importc: "_mm256_testz_si256".}
proc cvtepu8_epi16*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi16".}
proc cvtepu8_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi32".}
proc cvtepu16_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepu16_epi32".}
proc cvtepi8_epi16*(a: M128i): M256i {.importc: "_mm256_cvtepi8_epi16".}
proc cvtepi8_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepi8_epi32".}
proc cvtepi16_epi32*(a: M128i): M256i {.importc: "_mm256_cvtepi16_epi32".}
proc broadcastb_epi8*(a: M128i): M256i {.importc: "_mm256_broadcastb_epi8".}
proc broadcastw_epi16*(a: M128i): M256i {.importc: "_mm256_broadcastw_epi16".}
proc broadcastd_epi32*(a: M128i): M256i {.importc: "_mm256_broadcastd_epi32".}
proc broadcastq_epi64*(a: M128i): M256i {.importc: "_mm256_broadcastq_epi64".}

# ---- 128-bit integer ----
proc mm_loadu*(a: pointer): M128i {.importc: "_mm_loadu_si128".}
proc mm_load*(a: pointer): M128i {.importc: "_mm_load_si128".}
proc mm_storeu*(a: pointer; b: M128i) {.importc: "_mm_storeu_si128".}
proc mm_store*(a: pointer; b: M128i) {.importc: "_mm_store_si128".}
proc mm_setzero*(): M128i {.importc: "_mm_setzero_si128".}
proc mm_setzero_si128*(): M128i {.importc: "_mm_setzero_si128".}
proc mm_set1_epi8*(a: int8): M128i {.importc: "_mm_set1_epi8".}
proc mm_set1_epi16*(a: int16): M128i {.importc: "_mm_set1_epi16".}
proc mm_set1_epi32*(a: int32): M128i {.importc: "_mm_set1_epi32".}
proc mm_set1_epi64x*(a: int64): M128i {.importc: "_mm_set1_epi64x".}
proc mm_set_epi8*(e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e12, e13, e14, e15: int8): M128i {.importc: "_mm_set_epi8".}
proc mm_setr_epi8*(e0, e1, e2, e3, e4, e5, e6, e7, e8, e9, e10, e11, e12, e13, e14, e15: int8): M128i {.importc: "_mm_setr_epi8".}
proc mm_set_epi16*(e0, e1, e2, e3, e4, e5, e6, e7: int16): M128i {.importc: "_mm_set_epi16".}
proc mm_setr_epi16*(e0, e1, e2, e3, e4, e5, e6, e7: int16): M128i {.importc: "_mm_setr_epi16".}
proc mm_set_epi32*(e0, e1, e2, e3: int32): M128i {.importc: "_mm_set_epi32".}
proc mm_setr_epi32*(e0, e1, e2, e3: int32): M128i {.importc: "_mm_setr_epi32".}
proc mm_add_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_add_epi8".}
proc mm_add_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_add_epi16".}
proc mm_add_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_add_epi32".}
proc mm_add_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_add_epi64".}
proc mm_sub_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_sub_epi8".}
proc mm_sub_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_sub_epi16".}
proc mm_sub_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_sub_epi32".}
proc mm_sub_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_sub_epi64".}
proc mm_adds_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_adds_epi8".}
proc mm_adds_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_adds_epi16".}
proc mm_adds_epu8*(a: M128i; b: M128i): M128i {.importc: "_mm_adds_epu8".}
proc mm_adds_epu16*(a: M128i; b: M128i): M128i {.importc: "_mm_adds_epu16".}
proc mm_subs_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_subs_epi8".}
proc mm_subs_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_subs_epi16".}
proc mm_subs_epu8*(a: M128i; b: M128i): M128i {.importc: "_mm_subs_epu8".}
proc mm_subs_epu16*(a: M128i; b: M128i): M128i {.importc: "_mm_subs_epu16".}
proc mm_min_epu8*(a: M128i; b: M128i): M128i {.importc: "_mm_min_epu8".}
proc mm_min_epu16*(a: M128i; b: M128i): M128i {.importc: "_mm_min_epu16".}
proc mm_min_epu32*(a: M128i; b: M128i): M128i {.importc: "_mm_min_epu32".}
proc mm_min_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_min_epi8".}
proc mm_min_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_min_epi16".}
proc mm_min_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_min_epi32".}
proc mm_max_epu8*(a: M128i; b: M128i): M128i {.importc: "_mm_max_epu8".}
proc mm_max_epu16*(a: M128i; b: M128i): M128i {.importc: "_mm_max_epu16".}
proc mm_max_epu32*(a: M128i; b: M128i): M128i {.importc: "_mm_max_epu32".}
proc mm_max_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_max_epi8".}
proc mm_max_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_max_epi16".}
proc mm_max_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_max_epi32".}
proc mm_avg_epu8*(a: M128i; b: M128i): M128i {.importc: "_mm_avg_epu8".}
proc mm_avg_epu16*(a: M128i; b: M128i): M128i {.importc: "_mm_avg_epu16".}
proc mm_sad_epu8*(a: M128i; b: M128i): M128i {.importc: "_mm_sad_epu8".}
proc mm_cmpeq_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_cmpeq_epi8".}
proc mm_cmpeq_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_cmpeq_epi16".}
proc mm_cmpeq_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_cmpeq_epi32".}
proc mm_cmpgt_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_cmpgt_epi8".}
proc mm_cmpgt_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_cmpgt_epi16".}
proc mm_cmpgt_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_cmpgt_epi32".}
proc mm_and_si128*(a: M128i; b: M128i): M128i {.importc: "_mm_and_si128".}
proc mm_or_si128*(a: M128i; b: M128i): M128i {.importc: "_mm_or_si128".}
proc mm_xor_si128*(a: M128i; b: M128i): M128i {.importc: "_mm_xor_si128".}
proc mm_andnot_si128*(a: M128i; b: M128i): M128i {.importc: "_mm_andnot_si128".}
proc mm_blendv_epi8*(a: M128i; b: M128i; c: M128i): M128i {.importc: "_mm_blendv_epi8".}
proc mm_blend_epi16C(a: M128i; b: M128i; k: cint): M128i {.importc: "_mm_blend_epi16".}
template mm_blend_epi16*(a: M128i; b: M128i; imm: static int): M128i =
  mm_blend_epi16C(a, b, static(cint(imm)))
proc mm_blend_epi32C(a: M128i; b: M128i; k: cint): M128i {.importc: "_mm_blend_epi32".}
template mm_blend_epi32*(a: M128i; b: M128i; imm: static int): M128i =
  mm_blend_epi32C(a, b, static(cint(imm)))
proc mm_maddubs_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_maddubs_epi16".}
proc mm_madd_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_madd_epi16".}
proc mm_mulhi_epu16*(a: M128i; b: M128i): M128i {.importc: "_mm_mulhi_epu16".}
proc mm_mulhi_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_mulhi_epi16".}
proc mm_mulhrs_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_mulhrs_epi16".}
proc mm_mullo_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_mullo_epi16".}
proc mm_mullo_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_mullo_epi32".}
proc mm_mul_epu32*(a: M128i; b: M128i): M128i {.importc: "_mm_mul_epu32".}
proc mm_mul_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_mul_epi32".}
proc mm_hadd_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_hadd_epi16".}
proc mm_hadd_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_hadd_epi32".}
proc mm_sign_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_sign_epi8".}
proc mm_sign_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_sign_epi16".}
proc mm_sign_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_sign_epi32".}
proc mm_abs_epi8*(a: M128i): M128i {.importc: "_mm_abs_epi8".}
proc mm_abs_epi16*(a: M128i): M128i {.importc: "_mm_abs_epi16".}
proc mm_abs_epi32*(a: M128i): M128i {.importc: "_mm_abs_epi32".}
proc mm_slli_epi16C(a: M128i; k: cint): M128i {.importc: "_mm_slli_epi16".}
template mm_slli_epi16*(a: M128i; imm: static int): M128i =
  mm_slli_epi16C(a, static(cint(imm)))
proc mm_slli_epi32C(a: M128i; k: cint): M128i {.importc: "_mm_slli_epi32".}
template mm_slli_epi32*(a: M128i; imm: static int): M128i =
  mm_slli_epi32C(a, static(cint(imm)))
proc mm_slli_epi64C(a: M128i; k: cint): M128i {.importc: "_mm_slli_epi64".}
template mm_slli_epi64*(a: M128i; imm: static int): M128i =
  mm_slli_epi64C(a, static(cint(imm)))
proc mm_srli_epi16C(a: M128i; k: cint): M128i {.importc: "_mm_srli_epi16".}
template mm_srli_epi16*(a: M128i; imm: static int): M128i =
  mm_srli_epi16C(a, static(cint(imm)))
proc mm_srli_epi32C(a: M128i; k: cint): M128i {.importc: "_mm_srli_epi32".}
template mm_srli_epi32*(a: M128i; imm: static int): M128i =
  mm_srli_epi32C(a, static(cint(imm)))
proc mm_srli_epi64C(a: M128i; k: cint): M128i {.importc: "_mm_srli_epi64".}
template mm_srli_epi64*(a: M128i; imm: static int): M128i =
  mm_srli_epi64C(a, static(cint(imm)))
proc mm_srai_epi16C(a: M128i; k: cint): M128i {.importc: "_mm_srai_epi16".}
template mm_srai_epi16*(a: M128i; imm: static int): M128i =
  mm_srai_epi16C(a, static(cint(imm)))
proc mm_srai_epi32C(a: M128i; k: cint): M128i {.importc: "_mm_srai_epi32".}
template mm_srai_epi32*(a: M128i; imm: static int): M128i =
  mm_srai_epi32C(a, static(cint(imm)))
proc mm_slli_si128C(a: M128i; k: cint): M128i {.importc: "_mm_slli_si128".}
template mm_slli_si128*(a: M128i; imm: static int): M128i =
  mm_slli_si128C(a, static(cint(imm)))
proc mm_srli_si128C(a: M128i; k: cint): M128i {.importc: "_mm_srli_si128".}
template mm_srli_si128*(a: M128i; imm: static int): M128i =
  mm_srli_si128C(a, static(cint(imm)))
proc mm_sll_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_sll_epi16".}
proc mm_sll_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_sll_epi32".}
proc mm_sll_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_sll_epi64".}
proc mm_srl_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_srl_epi16".}
proc mm_srl_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_srl_epi32".}
proc mm_srl_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_srl_epi64".}
proc mm_sra_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_sra_epi16".}
proc mm_sra_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_sra_epi32".}
proc mm_sllv_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_sllv_epi32".}
proc mm_sllv_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_sllv_epi64".}
proc mm_srlv_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_srlv_epi32".}
proc mm_srlv_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_srlv_epi64".}
proc mm_srav_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_srav_epi32".}
proc mm_alignr_epi8C(a: M128i; b: M128i; k: cint): M128i {.importc: "_mm_alignr_epi8".}
template mm_alignr_epi8*(a: M128i; b: M128i; imm: static int): M128i =
  mm_alignr_epi8C(a, b, static(cint(imm)))
proc mm_shuffle_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_shuffle_epi8".}
proc mm_shuffle_epi32C(a: M128i; k: cint): M128i {.importc: "_mm_shuffle_epi32".}
template mm_shuffle_epi32*(a: M128i; imm: static int): M128i =
  mm_shuffle_epi32C(a, static(cint(imm)))
proc mm_shufflelo_epi16C(a: M128i; k: cint): M128i {.importc: "_mm_shufflelo_epi16".}
template mm_shufflelo_epi16*(a: M128i; imm: static int): M128i =
  mm_shufflelo_epi16C(a, static(cint(imm)))
proc mm_shufflehi_epi16C(a: M128i; k: cint): M128i {.importc: "_mm_shufflehi_epi16".}
template mm_shufflehi_epi16*(a: M128i; imm: static int): M128i =
  mm_shufflehi_epi16C(a, static(cint(imm)))
proc mm_unpacklo_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_unpacklo_epi8".}
proc mm_unpacklo_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_unpacklo_epi16".}
proc mm_unpacklo_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_unpacklo_epi32".}
proc mm_unpacklo_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_unpacklo_epi64".}
proc mm_unpackhi_epi8*(a: M128i; b: M128i): M128i {.importc: "_mm_unpackhi_epi8".}
proc mm_unpackhi_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_unpackhi_epi16".}
proc mm_unpackhi_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_unpackhi_epi32".}
proc mm_unpackhi_epi64*(a: M128i; b: M128i): M128i {.importc: "_mm_unpackhi_epi64".}
proc mm_packus_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_packus_epi16".}
proc mm_packus_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_packus_epi32".}
proc mm_packs_epi16*(a: M128i; b: M128i): M128i {.importc: "_mm_packs_epi16".}
proc mm_packs_epi32*(a: M128i; b: M128i): M128i {.importc: "_mm_packs_epi32".}
proc mm_movemask_epi8*(a: M128i): cint {.importc: "_mm_movemask_epi8".}
proc mm_testz_si128*(a: M128i; b: M128i): cint {.importc: "_mm_testz_si128".}
proc mm_testz*(a: M128i; b: M128i): cint {.importc: "_mm_testz_si128".}
proc mm_cvtepu8_epi16*(a: M128i): M128i {.importc: "_mm_cvtepu8_epi16".}
proc mm_cvtepu8_epi32*(a: M128i): M128i {.importc: "_mm_cvtepu8_epi32".}
proc mm_cvtepu16_epi32*(a: M128i): M128i {.importc: "_mm_cvtepu16_epi32".}
proc mm_cvtepi8_epi16*(a: M128i): M128i {.importc: "_mm_cvtepi8_epi16".}
proc mm_cvtepi8_epi32*(a: M128i): M128i {.importc: "_mm_cvtepi8_epi32".}
proc mm_cvtepi16_epi32*(a: M128i): M128i {.importc: "_mm_cvtepi16_epi32".}
proc mm_broadcastb_epi8*(a: M128i): M128i {.importc: "_mm_broadcastb_epi8".}
proc mm_broadcastw_epi16*(a: M128i): M128i {.importc: "_mm_broadcastw_epi16".}
proc mm_broadcastd_epi32*(a: M128i): M128i {.importc: "_mm_broadcastd_epi32".}
proc mm_broadcastq_epi64*(a: M128i): M128i {.importc: "_mm_broadcastq_epi64".}

# ---- lane / cross-lane ----
proc permute2x128_si256C(a: M256i; b: M256i; k: cint): M256i {.importc: "_mm256_permute2x128_si256".}
template permute2x128_si256*(a: M256i; b: M256i; imm: static int): M256i =
  permute2x128_si256C(a, b, static(cint(imm)))
proc permute4x64_epi64C(a: M256i; k: cint): M256i {.importc: "_mm256_permute4x64_epi64".}
template permute4x64_epi64*(a: M256i; imm: static int): M256i =
  permute4x64_epi64C(a, static(cint(imm)))
proc permutevar8x32_epi32*(a: M256i; b: M256i): M256i {.importc: "_mm256_permutevar8x32_epi32".}
proc inserti128_si256C(a: M256i; b: M128i; k: cint): M256i {.importc: "_mm256_inserti128_si256".}
template inserti128_si256*(a: M256i; b: M128i; imm: static int): M256i =
  inserti128_si256C(a, b, static(cint(imm)))
proc extracti128_si256C(a: M256i; k: cint): M128i {.importc: "_mm256_extracti128_si256".}
template extracti128_si256*(a: M256i; imm: static int): M128i =
  extracti128_si256C(a, static(cint(imm)))
proc castsi128_si256*(a: M128i): M256i {.importc: "_mm256_castsi128_si256".}
proc zextsi128_si256*(a: M128i): M256i {.importc: "_mm256_zextsi128_si256".}
proc castsi256_si128*(a: M256i): M128i {.importc: "_mm256_castsi256_si128".}
proc broadcastsi128_si256*(a: M128i): M256i {.importc: "_mm256_broadcastsi128_si256".}
## gather: `base` + index*scale bytes; scale is 1, 2, 4 or 8.
proc i32gather_epi32C(a: pointer; b: M256i; k: cint): M256i {.importc: "_mm256_i32gather_epi32".}
template i32gather_epi32*(a: pointer; b: M256i; imm: static int): M256i =
  i32gather_epi32C(a, b, static(cint(imm)))

# ---- 128-bit moves ----
proc mm_loadl_epi64*(a: pointer): M128i {.importc: "_mm_loadl_epi64".}
proc mm_storel_epi64*(a: pointer; b: M128i) {.importc: "_mm_storel_epi64".}
proc mm_loadu_si32*(a: pointer): M128i {.importc: "_mm_loadu_si32".}
proc mm_cvtsi32_si128*(a: int32): M128i {.importc: "_mm_cvtsi32_si128".}
proc mm_cvtsi128_si32*(a: M128i): cint {.importc: "_mm_cvtsi128_si32".}
proc mm_cvtsi64_si128*(a: int64): M128i {.importc: "_mm_cvtsi64_si128".}
proc mm_cvtsi128_si64*(a: M128i): int64 {.importc: "_mm_cvtsi128_si64".}
proc mm_extract_epi32C(a: M128i; k: cint): cint {.importc: "_mm_extract_epi32".}
template mm_extract_epi32*(a: M128i; imm: static int): cint =
  mm_extract_epi32C(a, static(cint(imm)))
proc mm_insert_epi32C(a: M128i; b: int32; k: cint): M128i {.importc: "_mm_insert_epi32".}
template mm_insert_epi32*(a: M128i; b: int32; imm: static int): M128i =
  mm_insert_epi32C(a, b, static(cint(imm)))

# ---- float (no FMA: only -mavx2 is enabled) ----
proc loadu_ps*(a: pointer): M256 {.importc: "_mm256_loadu_ps".}
proc load_ps*(a: pointer): M256 {.importc: "_mm256_load_ps".}
proc storeu_ps*(a: pointer; b: M256) {.importc: "_mm256_storeu_ps".}
proc store_ps*(a: pointer; b: M256) {.importc: "_mm256_store_ps".}
proc setzero_ps*(): M256 {.importc: "_mm256_setzero_ps".}
proc set1_ps*(a: cfloat): M256 {.importc: "_mm256_set1_ps".}
proc add_ps*(a: M256; b: M256): M256 {.importc: "_mm256_add_ps".}
proc sub_ps*(a: M256; b: M256): M256 {.importc: "_mm256_sub_ps".}
proc mul_ps*(a: M256; b: M256): M256 {.importc: "_mm256_mul_ps".}
proc div_ps*(a: M256; b: M256): M256 {.importc: "_mm256_div_ps".}
proc min_ps*(a: M256; b: M256): M256 {.importc: "_mm256_min_ps".}
proc max_ps*(a: M256; b: M256): M256 {.importc: "_mm256_max_ps".}
proc sqrt_ps*(a: M256): M256 {.importc: "_mm256_sqrt_ps".}
proc rcp_ps*(a: M256): M256 {.importc: "_mm256_rcp_ps".}
proc rsqrt_ps*(a: M256): M256 {.importc: "_mm256_rsqrt_ps".}
proc floor_ps*(a: M256): M256 {.importc: "_mm256_floor_ps".}
proc ceil_ps*(a: M256): M256 {.importc: "_mm256_ceil_ps".}
proc and_ps*(a: M256; b: M256): M256 {.importc: "_mm256_and_ps".}
proc or_ps*(a: M256; b: M256): M256 {.importc: "_mm256_or_ps".}
proc xor_ps*(a: M256; b: M256): M256 {.importc: "_mm256_xor_ps".}
proc andnot_ps*(a: M256; b: M256): M256 {.importc: "_mm256_andnot_ps".}
proc blendv_ps*(a: M256; b: M256; c: M256): M256 {.importc: "_mm256_blendv_ps".}
proc hadd_ps*(a: M256; b: M256): M256 {.importc: "_mm256_hadd_ps".}
proc unpacklo_ps*(a: M256; b: M256): M256 {.importc: "_mm256_unpacklo_ps".}
proc unpackhi_ps*(a: M256; b: M256): M256 {.importc: "_mm256_unpackhi_ps".}
proc movemask_ps*(a: M256): cint {.importc: "_mm256_movemask_ps".}
proc cvtepi32_ps*(a: M256i): M256 {.importc: "_mm256_cvtepi32_ps".}
proc cvttps_epi32*(a: M256): M256i {.importc: "_mm256_cvttps_epi32".}
proc cvtps_epi32*(a: M256): M256i {.importc: "_mm256_cvtps_epi32".}
proc castps_si256*(a: M256): M256i {.importc: "_mm256_castps_si256".}
proc castsi256_ps*(a: M256i): M256 {.importc: "_mm256_castsi256_ps".}
proc cmp_psC(a: M256; b: M256; k: cint): M256 {.importc: "_mm256_cmp_ps".}
template cmp_ps*(a: M256; b: M256; imm: static int): M256 =
  cmp_psC(a, b, static(cint(imm)))
proc shuffle_psC(a: M256; b: M256; k: cint): M256 {.importc: "_mm256_shuffle_ps".}
template shuffle_ps*(a: M256; b: M256; imm: static int): M256 =
  shuffle_psC(a, b, static(cint(imm)))
proc permute2f128_psC(a: M256; b: M256; k: cint): M256 {.importc: "_mm256_permute2f128_ps".}
template permute2f128_ps*(a: M256; b: M256; imm: static int): M256 =
  permute2f128_psC(a, b, static(cint(imm)))
{.pop.}
