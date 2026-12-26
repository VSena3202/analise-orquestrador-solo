## Ligações mínimas às instruções vetoriais do compilador (AVX2/FMA/BMI).
## Endereços são `int`, o que mantém a aritmética de ponteiros legível.
{.passC: "-mavx2 -mfma -mbmi -mbmi2 -mpopcnt -mtune=haswell -funroll-loops".}

{.push header: "<immintrin.h>".}
type
  V* {.importc: "__m256i", bycopy.} = object
  X* {.importc: "__m128i", bycopy.} = object
  F* {.importc: "__m256", bycopy.} = object
proc loaduV(p: pointer): V {.importc: "_mm256_loadu_si256".}
proc storeuV(p: pointer, a: V) {.importc: "_mm256_storeu_si256".}
proc loaduX(p: pointer): X {.importc: "_mm_loadu_si128".}
proc storeuX(p: pointer, a: X) {.importc: "_mm_storeu_si128".}
proc castXV(a: X): V {.importc: "_mm256_castsi128_si256".}
proc castVX(a: V): X {.importc: "_mm256_castsi256_si128".}
proc ins128(a: V, b: X, i: cint): V {.importc: "_mm256_inserti128_si256".}
proc ext128(a: V, i: cint): X {.importc: "_mm256_extracti128_si256".}
proc set1b*(a: cchar): V {.importc: "_mm256_set1_epi8".}
proc set16*(a: cshort): V {.importc: "_mm256_set1_epi16".}
proc set32*(a: cint): V {.importc: "_mm256_set1_epi32".}
proc bcastX*(a: X): V {.importc: "_mm256_broadcastsi128_si256".}
proc bcastB*(a: X): V {.importc: "_mm256_broadcastb_epi8".}
proc bcastW*(a: X): V {.importc: "_mm256_broadcastw_epi16".}
proc zeroV*(): V {.importc: "_mm256_setzero_si256".}
proc cnt*(a: cint): X {.importc: "_mm_cvtsi32_si128".}
proc add8*(a, b: V): V {.importc: "_mm256_add_epi8".}
proc sub8*(a, b: V): V {.importc: "_mm256_sub_epi8".}
proc adds8*(a, b: V): V {.importc: "_mm256_adds_epu8".}
proc subs8*(a, b: V): V {.importc: "_mm256_subs_epu8".}
proc avg8*(a, b: V): V {.importc: "_mm256_avg_epu8".}
proc min8*(a, b: V): V {.importc: "_mm256_min_epu8".}
proc max8*(a, b: V): V {.importc: "_mm256_max_epu8".}
proc eq8*(a, b: V): V {.importc: "_mm256_cmpeq_epi8".}
proc vand*(a, b: V): V {.importc: "_mm256_and_si256".}
proc vandn*(a, b: V): V {.importc: "_mm256_andnot_si256".}
proc vor*(a, b: V): V {.importc: "_mm256_or_si256".}
proc vxor*(a, b: V): V {.importc: "_mm256_xor_si256".}
proc blendv*(a, b, m: V): V {.importc: "_mm256_blendv_epi8".}
proc testz*(a, b: V): cint {.importc: "_mm256_testz_si256".}
proc movmsk*(a: V): uint32 {.importc: "(unsigned)_mm256_movemask_epi8".}
proc shuf8*(a, b: V): V {.importc: "_mm256_shuffle_epi8".}
proc maddubs*(a, b: V): V {.importc: "_mm256_maddubs_epi16".}
proc maddwd*(a, b: V): V {.importc: "_mm256_madd_epi16".}
proc add16*(a, b: V): V {.importc: "_mm256_add_epi16".}
proc sub16*(a, b: V): V {.importc: "_mm256_sub_epi16".}
proc max16*(a, b: V): V {.importc: "_mm256_max_epi16".}
proc abs16*(a: V): V {.importc: "_mm256_abs_epi16".}
proc mullo16*(a, b: V): V {.importc: "_mm256_mullo_epi16".}
proc mulhu16*(a, b: V): V {.importc: "_mm256_mulhi_epu16".}
proc srl16*(a: V, c: X): V {.importc: "_mm256_srl_epi16".}
proc sll16*(a: V, c: X): V {.importc: "_mm256_sll_epi16".}
proc srli16*(a: V, c: cint): V {.importc: "_mm256_srli_epi16".}
proc slli16*(a: V, c: cint): V {.importc: "_mm256_slli_epi16".}
proc add32*(a, b: V): V {.importc: "_mm256_add_epi32".}
proc srai32*(a: V, c: cint): V {.importc: "_mm256_srai_epi32".}
proc mullo32*(a, b: V): V {.importc: "_mm256_mullo_epi32".}
proc packs32*(a, b: V): V {.importc: "_mm256_packs_epi32".}
proc packus16*(a, b: V): V {.importc: "_mm256_packus_epi16".}
proc bslli*(a: V, c: cint): V {.importc: "_mm256_slli_si256".}
proc alignr*(a, b: V, c: cint): V {.importc: "_mm256_alignr_epi8".}
proc perm64*(a: V, c: cint): V {.importc: "_mm256_permute4x64_epi64".}
proc mpsad*(a, b: V, c: cint): V {.importc: "_mm256_mpsadbw_epu8".}
proc widen8*(a: X): V {.importc: "_mm256_cvtepu8_epi16".}
proc perm128*(a, b: V, c: cint): V {.importc: "_mm256_permute2x128_si256".}
proc lo8*(a, b: V): V {.importc: "_mm256_unpacklo_epi8".}
proc hi8*(a, b: V): V {.importc: "_mm256_unpackhi_epi8".}
proc lo16*(a, b: V): V {.importc: "_mm256_unpacklo_epi16".}
proc hi16*(a, b: V): V {.importc: "_mm256_unpackhi_epi16".}
proc lo32*(a, b: V): V {.importc: "_mm256_unpacklo_epi32".}
proc hi32*(a, b: V): V {.importc: "_mm256_unpackhi_epi32".}
proc lo64*(a, b: V): V {.importc: "_mm256_unpacklo_epi64".}
proc hi64*(a, b: V): V {.importc: "_mm256_unpackhi_epi64".}
proc toF*(a: V): F {.importc: "_mm256_castsi256_ps".}
proc toI*(a: F): V {.importc: "_mm256_castps_si256".}
proc fmadd*(a, b, c: F): F {.importc: "_mm256_fmadd_ps".}
proc mulF*(a, b: F): F {.importc: "_mm256_mul_ps".}
proc subF*(a, b: F): F {.importc: "_mm256_sub_ps".}
{.pop.}
proc ctz64*(x: uint64): cint {.importc: "__builtin_ctzll", nodecl.}
proc popcnt64*(x: uint64): cint {.importc: "__builtin_popcountll", nodecl.}

template p8*(a: int): untyped = cast[ptr uint8](a)[]
template p16*(a: int): untyped = cast[ptr uint16](a)[]
template p32*(a: int): untyped = cast[ptr uint32](a)[]
template p64*(a: int): untyped = cast[ptr uint64](a)[]
template pInt*(a: int): untyped = cast[ptr int](a)[]
template ld*(a: int): V = loaduV(cast[pointer](a))
template st*(a: int, v: V) = storeuV(cast[pointer](a), v)
template ldx*(a: int): X = loaduX(cast[pointer](a))
template st0*(a: int, v: V) = storeuX(cast[pointer](a), castVX(v))
template st1*(a: int, v: V) = storeuX(cast[pointer](a), ext128(v, 1))
template ld2*(a, b: int): V = ins128(castXV(ldx(a)), ldx(b), 1)
template adr*(x: untyped): int = cast[int](unsafeAddr x)
template set8*(x: int): V = set1b(cast[cchar](uint8(x and 255)))
proc rep16*(b: array[16, uint8]): V {.inline.} = bcastX(ldx(adr b))
