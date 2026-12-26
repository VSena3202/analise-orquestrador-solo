## Declarações dos intrínsecos AVX2/FMA do compilador usados pelos filtros.
## São apenas ligações `importc`; nenhum código C é embutido no projeto.

type
  V* {.importc: "__m256i", header: "<immintrin.h>", bycopy.} = object
  F* {.importc: "__m256", header: "<immintrin.h>", bycopy.} = object
  X* {.importc: "__m128i", header: "<immintrin.h>", bycopy.} = object
  P* = ptr UncheckedArray[uint8]

{.push header: "<immintrin.h>", nodecl.}
proc loadV(p: pointer): V {.importc: "_mm256_loadu_si256".}
proc storeV(p: pointer, v: V) {.importc: "_mm256_storeu_si256".}
proc loadX(p: pointer): X {.importc: "_mm_loadu_si128".}
proc storeX(p: pointer, v: X) {.importc: "_mm_storeu_si128".}
proc loadF(p: pointer): F {.importc: "_mm256_loadu_ps".}
proc storeF(p: pointer, v: F) {.importc: "_mm256_storeu_ps".}
proc zero*(): V {.importc: "_mm256_setzero_si256".}
proc set1b*(x: cchar): V {.importc: "_mm256_set1_epi8".}
proc set1w*(x: cshort): V {.importc: "_mm256_set1_epi16".}
proc set1d*(x: cint): V {.importc: "_mm256_set1_epi32".}
proc set1f*(x: cfloat): F {.importc: "_mm256_set1_ps".}

proc `and`*(a, b: V): V {.importc: "_mm256_and_si256".}
proc `or`*(a, b: V): V {.importc: "_mm256_or_si256".}
proc `xor`*(a, b: V): V {.importc: "_mm256_xor_si256".}
proc andnot*(a, b: V): V {.importc: "_mm256_andnot_si256".}   ## (not a) and b
proc testz*(a, b: V): cint {.importc: "_mm256_testz_si256".}

proc addb*(a, b: V): V {.importc: "_mm256_add_epi8".}
proc subb*(a, b: V): V {.importc: "_mm256_sub_epi8".}
proc addub*(a, b: V): V {.importc: "_mm256_adds_epu8".}
proc subub*(a, b: V): V {.importc: "_mm256_subs_epu8".}
proc maxub*(a, b: V): V {.importc: "_mm256_max_epu8".}
proc minub*(a, b: V): V {.importc: "_mm256_min_epu8".}
proc avgub*(a, b: V): V {.importc: "_mm256_avg_epu8".}
proc eqb*(a, b: V): V {.importc: "_mm256_cmpeq_epi8".}
proc gtb*(a, b: V): V {.importc: "_mm256_cmpgt_epi8".}
proc blendb*(a, b, m: V): V {.importc: "_mm256_blendv_epi8".}  ## m ? b : a
proc maskb*(a: V): cint {.importc: "_mm256_movemask_epi8".}
proc shufb*(a, m: V): V {.importc: "_mm256_shuffle_epi8".}
proc maddub*(a, b: V): V {.importc: "_mm256_maddubs_epi16".}

proc addw*(a, b: V): V {.importc: "_mm256_add_epi16".}
proc addsw*(a, b: V): V {.importc: "_mm256_adds_epi16".}
proc subw*(a, b: V): V {.importc: "_mm256_sub_epi16".}
proc absw*(a: V): V {.importc: "_mm256_abs_epi16".}
proc maxw*(a, b: V): V {.importc: "_mm256_max_epi16".}
proc avguw*(a, b: V): V {.importc: "_mm256_avg_epu16".}
proc mullw*(a, b: V): V {.importc: "_mm256_mullo_epi16".}
proc mulhrsw*(a, b: V): V {.importc: "_mm256_mulhrs_epi16".}
proc packsw*(a, b: V): V {.importc: "_mm256_packs_epi16".}
proc packusw*(a, b: V): V {.importc: "_mm256_packus_epi16".}
proc packusd*(a, b: V): V {.importc: "_mm256_packus_epi32".}
proc sad4*(a, b: V, n: cint): V {.importc: "_mm256_mpsadbw_epu8".}
proc loadZx*(x: X): V {.importc: "_mm256_cvtepu8_epi16".}
proc sxwd*(x: X): V {.importc: "_mm256_cvtepi16_epi32".}

proc unlob*(a, b: V): V {.importc: "_mm256_unpacklo_epi8".}
proc unhib*(a, b: V): V {.importc: "_mm256_unpackhi_epi8".}
proc unlow*(a, b: V): V {.importc: "_mm256_unpacklo_epi16".}
proc unhiw*(a, b: V): V {.importc: "_mm256_unpackhi_epi16".}
proc unlod*(a, b: V): V {.importc: "_mm256_unpacklo_epi32".}
proc unhid*(a, b: V): V {.importc: "_mm256_unpackhi_epi32".}
proc unloq*(a, b: V): V {.importc: "_mm256_unpacklo_epi64".}
proc unhiq*(a, b: V): V {.importc: "_mm256_unpackhi_epi64".}

proc bslli*(a: V, n: cint): V {.importc: "_mm256_bslli_epi128".}
proc alignr*(a, b: V, n: cint): V {.importc: "_mm256_alignr_epi8".}
proc perm2*(a, b: V, n: cint): V {.importc: "_mm256_permute2x128_si256".}
proc permq*(a: V, n: cint): V {.importc: "_mm256_permute4x64_epi64".}
proc permd*(a, idx: V): V {.importc: "_mm256_permutevar8x32_epi32".}
proc lo128*(a: V): X {.importc: "_mm256_castsi256_si128".}
proc hi128*(a: V, n: cint): X {.importc: "_mm256_extracti128_si256".}
proc gatherRaw(src: V, base: pointer, idx, mask: V, scale: cint): V
  {.importc: "_mm256_mask_i32gather_epi32".}
proc setr*(a, b, c, d, e, f, g, h: cint): V {.importc: "_mm256_setr_epi32".}

proc cvt*(a: V): F {.importc: "_mm256_cvtepi32_ps".}
proc rnd*(a: F): V {.importc: "_mm256_cvtps_epi32".}
proc addf*(a, b: F): F {.importc: "_mm256_add_ps".}
proc mulf*(a, b: F): F {.importc: "_mm256_mul_ps".}
proc divf*(a, b: F): F {.importc: "_mm256_div_ps".}

proc ctz64*(x: uint64): cint {.importc: "_tzcnt_u64".}
proc blsr64*(x: uint64): uint64 {.importc: "_blsr_u64".}
proc popcnt64*(x: uint64): cint {.importc: "_mm_popcnt_u64".}
{.pop.}

template `+!`*(p: pointer, n: SomeInteger): P = cast[P](cast[int](p) +% int(n))
template `<%`*(a, b: P): bool = cast[int](a) < cast[int](b)
template ld*(p: pointer): V = loadV(p)
template st*(p: pointer, v: V) = storeV(p, v)
template ldx*(p: pointer): X = loadX(p)
template stx*(p: pointer, v: X) = storeX(p, v)
template ldf*(p: pointer): F = loadF(p)
template stf*(p: pointer, v: F) = storeF(p, v)
template zx*(p: pointer): V = loadZx(loadX(p))
template bset*(x: int): V = set1b(cast[cchar](uint8(x and 255)))
template wset*(x: int): V = set1w(cast[cshort](uint16(x and 0xFFFF)))
template gather*(base: pointer, idx, ones: V): V = gatherRaw(ones, base, idx, ones, 1)
