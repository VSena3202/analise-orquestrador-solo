## Vocabulário SIMD: ligação direta aos intrínsecos do compilador (AVX2) e
## utilitários de desenrolamento e transposição usados pelos filtros.
## Cada módulo que importa este deve declarar `{.localPassC: "-mavx2".}`.
import std/macros

{.pragma: imm, header: "immintrin.h", nodecl.}
type
  V* {.importc: "__m256i", imm, bycopy.} = object
  F* {.importc: "__m256", imm, bycopy.} = object
  X {.importc: "__m128i", imm, bycopy.} = object
  Bytes* = ptr UncheckedArray[uint8]
  Words* = ptr UncheckedArray[uint16]

proc load*(p: pointer): V {.importc: "_mm256_loadu_si256", imm.}
proc loadOnce*(p: pointer): V {.importc: "_mm256_lddqu_si256", imm.}
  ## Igual a `load`, mas o compilador não repete a leitura a cada uso.
proc store*(p: pointer, v: V) {.importc: "_mm256_storeu_si256", imm.}
proc loadF*(p: ptr float32): F {.importc: "_mm256_loadu_ps", imm.}
proc storeF*(p: ptr float32, v: F) {.importc: "_mm256_storeu_ps", imm.}
proc load128(p: pointer): X {.importc: "_mm_loadu_si128", imm.}
proc store128(p: pointer, v: X) {.importc: "_mm_storeu_si128", imm.}
proc widen(x: X): V {.importc: "_mm256_castsi128_si256", imm.}
proc low(x: V): X {.importc: "_mm256_castsi256_si128", imm.}
proc insert(a: V, b: X, i: cint): V {.importc: "_mm256_inserti128_si256", imm.}
proc extract(a: V, i: cint): X {.importc: "_mm256_extracti128_si256", imm.}
proc u8to16(x: X): V {.importc: "_mm256_cvtepu8_epi16", imm.}

proc zero*(): V {.importc: "_mm256_setzero_si256", imm.}
proc set8*(x: cint): V {.importc: "_mm256_set1_epi8", imm.}
proc set16*(x: cint): V {.importc: "_mm256_set1_epi16", imm.}
proc set32*(x: cint): V {.importc: "_mm256_set1_epi32", imm.}
proc setF*(x: cfloat): F {.importc: "_mm256_set1_ps", imm.}

proc add8*(a, b: V): V {.importc: "_mm256_add_epi8", imm.}
proc sub8*(a, b: V): V {.importc: "_mm256_sub_epi8", imm.}
proc adds8*(a, b: V): V {.importc: "_mm256_adds_epu8", imm.}
proc subs8*(a, b: V): V {.importc: "_mm256_subs_epu8", imm.}
proc min8*(a, b: V): V {.importc: "_mm256_min_epu8", imm.}
proc max8*(a, b: V): V {.importc: "_mm256_max_epu8", imm.}
proc avg8*(a, b: V): V {.importc: "_mm256_avg_epu8", imm.}
proc eq8*(a, b: V): V {.importc: "_mm256_cmpeq_epi8", imm.}
proc add16*(a, b: V): V {.importc: "_mm256_add_epi16", imm.}
proc sub16*(a, b: V): V {.importc: "_mm256_sub_epi16", imm.}
proc abs16*(a: V): V {.importc: "_mm256_abs_epi16", imm.}
proc max16*(a, b: V): V {.importc: "_mm256_max_epi16", imm.}
proc mulhi16*(a, b: V): V {.importc: "_mm256_mulhi_epu16", imm.}
proc madd8*(a, b: V): V {.importc: "_mm256_maddubs_epi16", imm.}
proc madd16*(a, b: V): V {.importc: "_mm256_madd_epi16", imm.}
proc shr16*(a: V, n: cint): V {.importc: "_mm256_srli_epi16", imm.}
proc shl16*(a: V, n: cint): V {.importc: "_mm256_slli_epi16", imm.}
proc sar32*(a: V, n: cint): V {.importc: "_mm256_srai_epi32", imm.}
proc shlLane*(a: V, n: cint): V {.importc: "_mm256_slli_si256", imm.}
proc add32*(a, b: V): V {.importc: "_mm256_add_epi32", imm.}
proc `and`*(a, b: V): V {.importc: "_mm256_and_si256", imm.}
proc `or`*(a, b: V): V {.importc: "_mm256_or_si256", imm.}
proc `xor`*(a, b: V): V {.importc: "_mm256_xor_si256", imm.}
proc andNot*(notA, b: V): V {.importc: "_mm256_andnot_si256", imm.}
  ## (não notA) e b
proc blend*(a, b, mask: V): V {.importc: "_mm256_blendv_epi8", imm.}
  ## b onde a máscara está ligada, a no resto
proc anyBit(a, b: V): cint {.importc: "_mm256_testz_si256", imm.}
proc shuffle*(a, idx: V): V {.importc: "_mm256_shuffle_epi8", imm.}
proc alignr*(hi, lo: V, n: cint): V {.importc: "_mm256_alignr_epi8", imm.}
proc perm2*(a, b: V, sel: cint): V {.importc: "_mm256_permute2x128_si256", imm.}
proc packs32*(a, b: V): V {.importc: "_mm256_packs_epi32", imm.}
proc packus16*(a, b: V): V {.importc: "_mm256_packus_epi16", imm.}
proc unpackLo(a, b: V): V {.importc: "_mm256_unpacklo_epi8", imm.}
proc unpackHi(a, b: V): V {.importc: "_mm256_unpackhi_epi8", imm.}
proc toF*(a: V): F {.importc: "_mm256_cvtepi32_ps", imm.}
proc roundI*(a: F): V {.importc: "_mm256_cvtps_epi32", imm.}
proc mulF*(a, b: F): F {.importc: "_mm256_mul_ps", imm.}
proc divF*(a, b: F): F {.importc: "_mm256_div_ps", imm.}

template any*(v: V): bool = anyBit(v, v) == 0

template at*(p: pointer, off: int): pointer =
  cast[pointer](cast[int](p) + off)

template loadU8as16*(p: pointer): V = u8to16(load128(p))

template pairLoad*(p: pointer, dist: int): V =
  ## 16 bytes de p na metade baixa e 16 bytes de p+dist na alta.
  insert(widen(load128(p)), load128(at(p, dist)), 1)

template pairStore*(p: pointer, dist: int, v: V) =
  store128(p, low(v))
  store128(at(p, dist), extract(v, 1))

proc substitute(n, id, lit: NimNode): NimNode =
  if n.kind in {nnkIdent, nnkSym} and n.eqIdent(id): return lit
  result = copyNimNode(n)
  for c in n: result.add substitute(c, id, lit)

macro unroll*(i: untyped, n: static int, body: untyped): untyped =
  ## Repete `body` n vezes com `i` trocado por um literal.
  result = newStmtList()
  for k in 0 ..< n:
    result.add newBlockStmt(substitute(body, i, newLit(k)))

template eachVec*(x: untyped, n: int, body: untyped) =
  ## x = 0, 32, 64... enquanto x < n, dois vetores por volta.
  block:
    var i = 0
    let last = n - 32
    while i < last:
      block:
        let x {.inject.} = i
        body
      block:
        let x {.inject.} = i + 32
        body
      i += 64
    if i < n:
      let x {.inject.} = i
      body

template weave4(a, b, c, d: V, o: untyped, k: static int) =
  let
    p = unpackLo(a, c)
    q = unpackHi(a, c)
    r = unpackLo(b, d)
    s = unpackHi(b, d)
  o[k] = unpackLo(p, r)
  o[k + 1] = unpackHi(p, r)
  o[k + 2] = unpackLo(q, s)
  o[k + 3] = unpackHi(q, s)

template transpose16*(src: untyped, o: untyped) =
  ## Transpõe 16x16 bytes em cada metade de 128 bits. `src(k)` fornece a
  ## linha k; `o` recebe as colunas. É a própria inversa.
  block:
    var e {.noinit.}, f {.noinit.}, g {.noinit.}: array[8, V]
    weave4(src(0), src(4), src(8), src(12), e, 0)
    weave4(src(2), src(6), src(10), src(14), e, 4)
    unroll(j, 4):
      f[2 * j] = unpackLo(e[j], e[j + 4])
      f[2 * j + 1] = unpackHi(e[j], e[j + 4])
    weave4(src(1), src(5), src(9), src(13), e, 0)
    weave4(src(3), src(7), src(11), src(15), e, 4)
    unroll(j, 4):
      g[2 * j] = unpackLo(e[j], e[j + 4])
      g[2 * j + 1] = unpackHi(e[j], e[j + 4])
    unroll(j, 8):
      o[2 * j] = unpackLo(f[j], g[j])
      o[2 * j + 1] = unpackHi(f[j], g[j])
