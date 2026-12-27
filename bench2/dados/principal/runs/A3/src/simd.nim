## Tipos e intrínsecos AVX2/FMA usados pelos núcleos. São apenas declarações dos
## builtins que o próprio GCC expõe em immintrin.h; não há C nem assembly embutido.
import std/macros

{.passC: "-mavx2 -mfma -fno-stack-protector -fno-asynchronous-unwind-tables".}

type
  M128i* {.importc: "__m128i", header: "immintrin.h", bycopy.} = object
    raw: array[2, int64]
  M256i* {.importc: "__m256i", header: "immintrin.h", bycopy.} = object
    raw: array[4, int64]
  M256* {.importc: "__m256", header: "immintrin.h", bycopy.} = object
    raw: array[8, float32]
  Bytes* = ptr UncheckedArray[uint8]

{.push header: "immintrin.h", nodecl.}
proc loadu256(p: pointer): M256i {.importc: "_mm256_loadu_si256".}
proc storeu256(p: pointer, a: M256i) {.importc: "_mm256_storeu_si256".}
proc loadu128(p: pointer): M128i {.importc: "_mm_loadu_si128".}
proc storeu128(p: pointer, a: M128i) {.importc: "_mm_storeu_si128".}
proc zero256*(): M256i {.importc: "_mm256_setzero_si256".}
proc set1x8*(a: cchar): M256i {.importc: "_mm256_set1_epi8".}
proc set1x16*(a: cshort): M256i {.importc: "_mm256_set1_epi16".}
proc set1x32*(a: cint): M256i {.importc: "_mm256_set1_epi32".}
proc set1ps*(a: cfloat): M256 {.importc: "_mm256_set1_ps".}
proc castPs*(a: M256i): M256 {.importc: "_mm256_castsi256_ps".}
proc castSi*(a: M256): M256i {.importc: "_mm256_castps_si256".}
proc cast256*(a: M128i): M256i {.importc: "_mm256_castsi128_si256".}
proc cast128*(a: M256i): M128i {.importc: "_mm256_castsi256_si128".}
proc inserti128*(a: M256i, b: M128i, i: cint): M256i {.importc: "_mm256_inserti128_si256".}
proc extracti128*(a: M256i, i: cint): M128i {.importc: "_mm256_extracti128_si256".}
proc perm2x128*(a, b: M256i, i: cint): M256i {.importc: "_mm256_permute2x128_si256".}
proc permq*(a: M256i, i: cint): M256i {.importc: "_mm256_permute4x64_epi64".}
proc alignr*(a, b: M256i, i: cint): M256i {.importc: "_mm256_alignr_epi8".}
proc unpacklo8*(a, b: M256i): M256i {.importc: "_mm256_unpacklo_epi8".}
proc unpackhi8*(a, b: M256i): M256i {.importc: "_mm256_unpackhi_epi8".}
proc shuffle8*(a, b: M256i): M256i {.importc: "_mm256_shuffle_epi8".}
proc blendv8*(a, b, m: M256i): M256i {.importc: "_mm256_blendv_epi8".}
proc `and`*(a, b: M256i): M256i {.importc: "_mm256_and_si256".}
proc `or`*(a, b: M256i): M256i {.importc: "_mm256_or_si256".}
proc `xor`*(a, b: M256i): M256i {.importc: "_mm256_xor_si256".}
proc andnot*(a, b: M256i): M256i {.importc: "_mm256_andnot_si256".}
proc add8*(a, b: M256i): M256i {.importc: "_mm256_add_epi8".}
proc sub8*(a, b: M256i): M256i {.importc: "_mm256_sub_epi8".}
proc adds8*(a, b: M256i): M256i {.importc: "_mm256_adds_epu8".}
proc subs8*(a, b: M256i): M256i {.importc: "_mm256_subs_epu8".}
proc avg8*(a, b: M256i): M256i {.importc: "_mm256_avg_epu8".}
proc min8*(a, b: M256i): M256i {.importc: "_mm256_min_epu8".}
proc max8*(a, b: M256i): M256i {.importc: "_mm256_max_epu8".}
proc eq8*(a, b: M256i): M256i {.importc: "_mm256_cmpeq_epi8".}
proc movemask8*(a: M256i): cint {.importc: "_mm256_movemask_epi8".}
proc add16*(a, b: M256i): M256i {.importc: "_mm256_add_epi16".}
proc sub16*(a, b: M256i): M256i {.importc: "_mm256_sub_epi16".}
proc abs16*(a: M256i): M256i {.importc: "_mm256_abs_epi16".}
proc max16*(a, b: M256i): M256i {.importc: "_mm256_max_epi16".}
proc mulhi16u*(a, b: M256i): M256i {.importc: "_mm256_mulhi_epu16".}
proc mulhrs16*(a, b: M256i): M256i {.importc: "_mm256_mulhrs_epi16".}
proc mullo16*(a, b: M256i): M256i {.importc: "_mm256_mullo_epi16".}
proc srl16*(a: M256i, n: cint): M256i {.importc: "_mm256_srli_epi16".}
proc sll16*(a: M256i, n: cint): M256i {.importc: "_mm256_slli_epi16".}
proc srlv16*(a: M256i, n: M128i): M256i {.importc: "_mm256_srl_epi16".}
proc cvtsi32*(a: cint): M128i {.importc: "_mm_cvtsi32_si128".}
proc maddubs*(a, b: M256i): M256i {.importc: "_mm256_maddubs_epi16".}
proc madd16*(a, b: M256i): M256i {.importc: "_mm256_madd_epi16".}
proc packus16*(a, b: M256i): M256i {.importc: "_mm256_packus_epi16".}
proc add32*(a, b: M256i): M256i {.importc: "_mm256_add_epi32".}
proc sub32*(a, b: M256i): M256i {.importc: "_mm256_sub_epi32".}
proc mullo32*(a, b: M256i): M256i {.importc: "_mm256_mullo_epi32".}
proc sll32*(a: M256i, n: cint): M256i {.importc: "_mm256_slli_epi32".}
proc srl32*(a: M256i, n: cint): M256i {.importc: "_mm256_srli_epi32".}
proc sra32*(a: M256i, n: cint): M256i {.importc: "_mm256_srai_epi32".}
proc cvtPs*(a: M256i): M256 {.importc: "_mm256_cvtepi32_ps".}
proc cvtRound*(a: M256): M256i {.importc: "_mm256_cvtps_epi32".}
proc addPs*(a, b: M256): M256 {.importc: "_mm256_add_ps".}
proc mulPs*(a, b: M256): M256 {.importc: "_mm256_mul_ps".}
proc divPs*(a, b: M256): M256 {.importc: "_mm256_div_ps".}
proc fmaddPs*(a, b, c: M256): M256 {.importc: "_mm256_fmadd_ps".}
proc cvtu8x16*(a: M128i): M256i {.importc: "_mm256_cvtepu8_epi16".}
proc cvtu16x32*(a: M128i): M256i {.importc: "_mm256_cvtepu16_epi32".}
{.pop.}

# Multiplicadores que somam cada elemento ao vizinho de cima numa só instrução.
# São variáveis de outro módulo para o GCC não os reescrever como desloca + soma.
var
  addLowByte*: int16
  addLowWord*: int32
  shiftHighByte*: int16    # mulhi por 256 = byte alto, com operando em memória

proc initMultipliers*() =
  addLowByte = 0x0101
  addLowWord = 0x00010001
  shiftHighByte = 0x0100

template load*(p: pointer): M256i = loadu256(p)
template load16*(p: pointer): M128i = loadu128(p)
template store*(p: pointer, v: M256i) = storeu256(p, v)
template store16*(p: pointer, v: M128i) = storeu128(p, v)
template `+!`*(p: pointer, n: SomeInteger): pointer =
  cast[pointer](cast[int](p) +% int(n))
template `+!`*(p: Bytes, n: SomeInteger): Bytes =
  cast[Bytes](cast[int](p) +% int(n))

proc replaceIdent(n: NimNode, name: string, v: int): NimNode =
  if n.kind in {nnkIdent, nnkSym} and n.eqIdent(name): return newLit(v)
  result = copyNimNode(n)
  for c in n: result.add replaceIdent(c, name, v)

macro unroll*(i: untyped, lo, hi: static[int], body: untyped): untyped =
  ## Repete `body` para i = lo..hi (constante em cada cópia).
  result = newStmtList()
  for k in lo..hi:
    result.add nnkBlockStmt.newTree(newEmptyNode(), replaceIdent(body, $i, k))

proc bytes32*(a: array[32, uint8]): M256i {.inline.} =
  var t = a
  load(addr t[0])

proc bytes16x2*(a: array[16, uint8]): M256i {.inline.} =
  var t {.noinit.}: array[32, uint8]
  for i in 0..15:
    t[i] = a[i]
    t[i + 16] = a[i]
  load(addr t[0])

template pairUp(d, q: untyped, x, y: M256i) =
  let u = x
  let v = y
  d[2*(q)] = unpacklo8(u, v)
  d[2*(q) + 1] = unpackhi8(u, v)

template transposeStream*(input, output: untyped) =
  ## Transpõe, em cada metade de 128 bits, uma matriz 16x16 de bytes: input(i) dá a
  ## linha i e output(i, v) recebe, em ordem crescente, a coluna i. São quatro
  ## embaralhamentos perfeitos; linhas ímpares e pares só se encontram no último,
  ## e processá-las em separado mantém poucos valores vivos nos 16 registradores.
  block:
    var a {.noinit.}, b {.noinit.}, c {.noinit.}: array[16, M256i]
    template half(o: static int) =
      unroll(q, 0, 3): pairUp(a, 2*q + o, input(2*q + o), input(2*q + o + 8))
      unroll(q, 0, 1): pairUp(b, 4*q + 2*o, a[4*q + 2*o], a[4*q + 2*o + 8])
      unroll(q, 0, 1): pairUp(b, 4*q + 2*o + 1, a[4*q + 2*o + 1], a[4*q + 2*o + 9])
      unroll(q, 0, 3): pairUp(c, q + 4*o, b[q + 4*o], b[q + 4*o + 8])
    half(1)
    half(0)
    unroll(q, 0, 7):
      let hi = unpackhi8(c[q], c[q + 8])
      output(2*q, unpacklo8(c[q], c[q + 8]))
      output(2*q + 1, hi)

proc copyRow*(dst, src: Bytes, n: int) =
  ## Copia n bytes arredondados a 32; as linhas têm folga para isso.
  var x = 0
  while x < n:
    store(dst +! x, load(src +! x))
    x += 32

proc zeroRow*(dst: Bytes, n: int) =
  var x = 0
  while x < n:
    store(dst +! x, zero256())
    x += 32
