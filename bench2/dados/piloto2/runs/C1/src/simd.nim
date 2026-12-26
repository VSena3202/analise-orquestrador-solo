## Vetores AVX2 de 32 bytes, expostos pelo cabeçalho de intrínsecos do próprio
## compilador, e utilitários de desenrolamento. Endereços circulam como `int`.
import std/macros
{.passC: "-mavx2".}

type
  V* {.importc: "__m256i", header: "<immintrin.h>", bycopy.} = object
  F* {.importc: "__m256", header: "<immintrin.h>", bycopy.} = object
  X {.importc: "__m128i", header: "<immintrin.h>", bycopy.} = object

{.push header: "<immintrin.h>", nodecl, noSideEffect.}
proc loadu(p: ptr V): V {.importc: "_mm256_loadu_si256".}
proc storeu(p: ptr V, v: V) {.importc: "_mm256_storeu_si256".}
proc loadu128(p: ptr X): X {.importc: "_mm_loadu_si128".}
proc storeu128(p: ptr X, v: X) {.importc: "_mm_storeu_si128".}
proc cast256(x: X): V {.importc: "_mm256_castsi128_si256".}
proc cast128(x: V): X {.importc: "_mm256_castsi256_si128".}
proc insert128(v: V, x: X, i: cint): V {.importc: "_mm256_inserti128_si256".}
proc extract128(v: V, i: cint): X {.importc: "_mm256_extracti128_si256".}
proc zero*(): V {.importc: "_mm256_setzero_si256".}
proc set8i(x: cchar): V {.importc: "_mm256_set1_epi8".}
proc set16i(x: cshort): V {.importc: "_mm256_set1_epi16".}
proc set32i(x: cint): V {.importc: "_mm256_set1_epi32".}
proc `and`*(a, b: V): V {.importc: "_mm256_and_si256".}
proc `or`*(a, b: V): V {.importc: "_mm256_or_si256".}
proc `xor`*(a, b: V): V {.importc: "_mm256_xor_si256".}
proc andnot*(a, b: V): V {.importc: "_mm256_andnot_si256".}
proc sub8*(a, b: V): V {.importc: "_mm256_sub_epi8".}
proc adds8*(a, b: V): V {.importc: "_mm256_adds_epu8".}
proc subs8*(a, b: V): V {.importc: "_mm256_subs_epu8".}
proc avg8*(a, b: V): V {.importc: "_mm256_avg_epu8".}
proc max8*(a, b: V): V {.importc: "_mm256_max_epu8".}
proc min8*(a, b: V): V {.importc: "_mm256_min_epu8".}
proc eq8*(a, b: V): V {.importc: "_mm256_cmpeq_epi8".}
proc blend8*(a, b, m: V): V {.importc: "_mm256_blendv_epi8".}
proc add16*(a, b: V): V {.importc: "_mm256_add_epi16".}
proc sub16*(a, b: V): V {.importc: "_mm256_sub_epi16".}
proc abs16*(a: V): V {.importc: "_mm256_abs_epi16".}
proc max16*(a, b: V): V {.importc: "_mm256_max_epi16".}
proc mulhi16*(a, b: V): V {.importc: "_mm256_mulhi_epu16".}
proc maddubs*(a, b: V): V {.importc: "_mm256_maddubs_epi16".}
proc madd16*(a, b: V): V {.importc: "_mm256_madd_epi16".}
proc srl16*(a: V, n: cint): V {.importc: "_mm256_srli_epi16".}
proc sll16*(a: V, n: cint): V {.importc: "_mm256_slli_epi16".}
proc add32*(a, b: V): V {.importc: "_mm256_add_epi32".}
proc sub32*(a, b: V): V {.importc: "_mm256_sub_epi32".}
proc mul32*(a, b: V): V {.importc: "_mm256_mullo_epi32".}
proc srl32*(a: V, n: cint): V {.importc: "_mm256_srli_epi32".}
proc sra32*(a: V, n: cint): V {.importc: "_mm256_srai_epi32".}
proc packs32*(a, b: V): V {.importc: "_mm256_packs_epi32".}
proc packus16*(a, b: V): V {.importc: "_mm256_packus_epi16".}
proc unpacklo8*(a, b: V): V {.importc: "_mm256_unpacklo_epi8".}
proc unpackhi8*(a, b: V): V {.importc: "_mm256_unpackhi_epi8".}
proc shuf8*(a, m: V): V {.importc: "_mm256_shuffle_epi8".}
proc bsll*(a: V, n: cint): V {.importc: "_mm256_slli_si256".}
proc alignr*(a, b: V, n: cint): V {.importc: "_mm256_alignr_epi8".}
proc perm128*(a, b: V, n: cint): V {.importc: "_mm256_permute2x128_si256".}
proc perm64*(a: V, n: cint): V {.importc: "_mm256_permute4x64_epi64".}
proc toF*(a: V): F {.importc: "_mm256_cvtepi32_ps".}
proc toI*(a: F): V {.importc: "_mm256_cvttps_epi32".}
proc asI*(a: F): V {.importc: "_mm256_castps_si256".}
proc asF*(a: V): F {.importc: "_mm256_castsi256_ps".}
proc `*`*(a, b: F): F {.importc: "_mm256_mul_ps".}
proc `/`*(a, b: F): F {.importc: "_mm256_div_ps".}
{.pop.}

template load*(a: int): V = loadu(cast[ptr V](a))
template store*(a: int, v: V) = storeu(cast[ptr V](a), v)
template loadF*(a: int): F = asF(load(a))
template set8*(x: int): V = set8i(cast[cchar](uint8(x)))
template set16*(x: int): V = set16i(cast[cshort](uint16(x)))
template set32*(x: int): V = set32i(cint(x))

template load2x128*(lo, hi: int): V =
  insert128(cast256(loadu128(cast[ptr X](lo))), loadu128(cast[ptr X](hi)), 1)
template storeLo*(a: int, v: V) = storeu128(cast[ptr X](a), cast128(v))
template storeHi*(a: int, v: V) = storeu128(cast[ptr X](a), extract128(v, 1))

template u8*(a: int): untyped = cast[ptr uint8](a)[]
template u16*(a: int): untyped = cast[ptr uint16](a)[]
template i32*(a: int): untyped = cast[ptr int32](a)[]
template px*(a: int): int = int(u8(a))

proc subst(n, id, val: NimNode): NimNode =
  if n.kind in {nnkIdent, nnkSym} and n.eqIdent(id): return val
  result = copyNimNode(n)
  for c in n: result.add subst(c, id, val)

macro unroll*(id: untyped, n: static int, body: untyped): untyped =
  ## Repete `body` n vezes com `id` trocado pelos literais 0..n-1.
  result = newStmtList()
  for k in 0 ..< n:
    result.add newBlockStmt(subst(body, id, newLit(k)))

template transpor16*(r: untyped) =
  ## Transpõe, em cada metade de 128 bits, a matriz 16x16 de r[0..15].
  ## Quatro embaralhamentos perfeitos equivalem à transposição.
  unroll(etapa, 4):
    var t {.noinit.}: array[16, V]
    unroll(k, 8):
      t[2*k] = unpacklo8(r[k], r[k + 8])
      t[2*k + 1] = unpackhi8(r[k], r[k + 8])
    unroll(k, 16):
      r[k] = t[k]

template linha*(base, passo, passo3: int, k: static int): int =
  ## base + k*passo, com `base` já avançada para o múltiplo de 4 anterior.
  when (k and 3) == 0: base
  elif (k and 3) == 1: base + passo
  elif (k and 3) == 2: base + 2*passo
  else: base + passo3

template carregarBloco*(r: untyped, origem, passo, passo3: int) =
  ## r[i] = 16 bytes da linha i | 16 bytes da linha i+16.
  block:
    var a = origem
    var b = origem + 16*passo
    unroll(i, 16):
      r[i] = load2x128(linha(a, passo, passo3, i), linha(b, passo, passo3, i))
      when (i and 3) == 3:
        a += 4*passo
        b += 4*passo

template gravarBloco*(r: untyped, destino: int, passo: static int) =
  ## Inversa de carregarBloco, com passo constante entre linhas.
  unroll(i, 16):
    storeLo(destino + i*passo, r[i])
    storeHi(destino + (i + 16)*passo, r[i])
