## Declarações dos intrínsecos AVX2 usados pelos núcleos vetoriais.
## Só há importação de funções do próprio compilador; nenhum código C embutido.
import std/macros

type
  V* {.importc: "__m256i", header: "<immintrin.h>", bycopy.} = object
  V128 {.importc: "__m128i", header: "<immintrin.h>", bycopy.} = object
  VF* {.importc: "__m256", header: "<immintrin.h>", bycopy.} = object
  Bytes* = ptr UncheckedArray[uint8]
  Words* = ptr UncheckedArray[uint16]

{.push header: "<immintrin.h>", nodecl, noSideEffect, raises: [].}
proc loadu(p: pointer): V {.importc: "_mm256_loadu_si256".}
proc storeu(p: pointer, a: V) {.importc: "_mm256_storeu_si256".}
proc loadu128(p: pointer): V128 {.importc: "_mm_loadu_si128".}
proc storeu128(p: pointer, a: V128) {.importc: "_mm_storeu_si128".}
proc cast256(a: V128): V {.importc: "_mm256_castsi128_si256".}
proc cast128(a: V): V128 {.importc: "_mm256_castsi256_si128".}
proc inserti128(a: V, b: V128, i: cint): V {.importc: "_mm256_inserti128_si256".}
proc extracti128(a: V, i: cint): V128 {.importc: "_mm256_extracti128_si256".}
proc zero*(): V {.importc: "_mm256_setzero_si256".}
proc set1b*(a: cint): V {.importc: "_mm256_set1_epi8".}
proc set1w*(a: cint): V {.importc: "_mm256_set1_epi16".}
proc set1d*(a: cint): V {.importc: "_mm256_set1_epi32".}
proc vand*(a, b: V): V {.importc: "_mm256_and_si256".}
proc vor*(a, b: V): V {.importc: "_mm256_or_si256".}
proc vxor*(a, b: V): V {.importc: "_mm256_xor_si256".}
proc vandnot*(a, b: V): V {.importc: "_mm256_andnot_si256".}
proc testz*(a, b: V): cint {.importc: "_mm256_testz_si256".}
proc addb*(a, b: V): V {.importc: "_mm256_add_epi8".}
proc subb*(a, b: V): V {.importc: "_mm256_sub_epi8".}
proc addsb*(a, b: V): V {.importc: "_mm256_adds_epu8".}
proc subsb*(a, b: V): V {.importc: "_mm256_subs_epu8".}
proc minb*(a, b: V): V {.importc: "_mm256_min_epu8".}
proc maxb*(a, b: V): V {.importc: "_mm256_max_epu8".}
proc avgb*(a, b: V): V {.importc: "_mm256_avg_epu8".}
proc eqb*(a, b: V): V {.importc: "_mm256_cmpeq_epi8".}
proc blendv*(a, b, m: V): V {.importc: "_mm256_blendv_epi8".}
proc shufb*(a, b: V): V {.importc: "_mm256_shuffle_epi8".}
proc unpacklob*(a, b: V): V {.importc: "_mm256_unpacklo_epi8".}
proc unpackhib*(a, b: V): V {.importc: "_mm256_unpackhi_epi8".}
proc unpacklow*(a, b: V): V {.importc: "_mm256_unpacklo_epi16".}
proc unpackhiw*(a, b: V): V {.importc: "_mm256_unpackhi_epi16".}
proc movemask*(a: V): cuint {.importc: "_mm256_movemask_epi8".}
proc sadb*(a, b: V): V {.importc: "_mm256_sad_epu8".}
proc maddubs*(a, b: V): V {.importc: "_mm256_maddubs_epi16".}
proc addw*(a, b: V): V {.importc: "_mm256_add_epi16".}
proc addsuw*(a, b: V): V {.importc: "_mm256_adds_epu16".}
proc subsuw*(a, b: V): V {.importc: "_mm256_subs_epu16".}
proc minuw*(a, b: V): V {.importc: "_mm256_min_epu16".}
proc subw*(a, b: V): V {.importc: "_mm256_sub_epi16".}
proc absw*(a: V): V {.importc: "_mm256_abs_epi16".}
proc maxsw*(a, b: V): V {.importc: "_mm256_max_epi16".}
proc maxuw*(a, b: V): V {.importc: "_mm256_max_epu16".}
proc mullow*(a, b: V): V {.importc: "_mm256_mullo_epi16".}
proc mulhiw*(a, b: V): V {.importc: "_mm256_mulhi_epu16".}
proc srlw*(a: V, n: cint): V {.importc: "_mm256_srli_epi16".}
proc sllw*(a: V, n: cint): V {.importc: "_mm256_slli_epi16".}
proc packusw*(a, b: V): V {.importc: "_mm256_packus_epi16".}
proc packusd*(a, b: V): V {.importc: "_mm256_packus_epi32".}
proc bslli*(a: V, n: cint): V {.importc: "_mm256_bslli_epi128".}
proc perm2x128*(a, b: V, n: cint): V {.importc: "_mm256_permute2x128_si256".}
proc perm4x64*(a: V, n: cint): V {.importc: "_mm256_permute4x64_epi64".}
proc addd*(a, b: V): V {.importc: "_mm256_add_epi32".}
proc mullod*(a, b: V): V {.importc: "_mm256_mullo_epi32".}
proc gtd*(a, b: V): V {.importc: "_mm256_cmpgt_epi32".}
proc srld*(a: V, n: cint): V {.importc: "_mm256_srli_epi32".}
proc cvtdf*(a: V): VF {.importc: "_mm256_cvtepi32_ps".}
proc cvtfd*(a: VF): V {.importc: "_mm256_cvtps_epi32".}
proc mulf*(a, b: VF): VF {.importc: "_mm256_mul_ps".}
proc divf*(a, b: VF): VF {.importc: "_mm256_div_ps".}
proc set1f*(a: cfloat): VF {.importc: "_mm256_set1_ps".}
proc fAsI*(a: VF): V {.importc: "_mm256_castps_si256".}
proc iAsF*(a: V): VF {.importc: "_mm256_castsi256_ps".}
proc loadxw(p: pointer): V128 {.importc: "_mm_loadu_si128".}
proc extbw(a: V128): V {.importc: "_mm256_cvtepu8_epi16".}
proc bcast128(a: V128): V {.importc: "_mm256_broadcastsi128_si256".}
{.pop.}

proc cpuHas(s: cstring): cint {.importc: "__builtin_cpu_supports", nodecl.}
proc cpuInit() {.importc: "__builtin_cpu_init", nodecl.}
proc hasAvx2*(): bool =
  cpuInit()
  {.cast(noSideEffect).}: result = cpuHas("avx2") != 0

template `+!`*(p: Bytes, o: int): Bytes = cast[Bytes](cast[int](p) + (o))
template `+!`*(p: Words, o: int): Words = cast[Words](cast[int](p) + (o) * 2)
template ld*(p: Bytes, o: int): V = loadu(cast[pointer](cast[int](p) + (o)))
template ld*(p: Words, o: int): V = loadu(cast[pointer](cast[int](p) + (o) * 2))
template st*(p: Bytes, o: int, v: V) = storeu(cast[pointer](cast[int](p) + (o)), v)
template st*(p: Words, o: int, v: V) = storeu(cast[pointer](cast[int](p) + (o) * 2), v)
# Colunas pares e ímpares em vetores de palavras: os pixels x..x+31 ocupam os
# 32 bytes de deslocamento x em cada um, mais `o` palavras.
template lw*(p: Words, x: int, o = 0): V = loadu(cast[pointer](cast[int](p) + (x) + 2 * (o)))
template sw*(p: Words, x: int, v: V) = storeu(cast[pointer](cast[int](p) + (x)), v)
template ld2x16*(p, q: Bytes): V = inserti128(cast256(loadu128(p)), loadu128(q), 1)
template st2x16*(p, q: Bytes, v: V) =
  storeu128(p, cast128(v)); storeu128(q, extracti128(v, 1))
template ldExt*(p: Bytes, o: int): V = extbw(loadxw(cast[pointer](cast[int](p) + (o))))
template ldTab*(a: array[16, uint8]): V = bcast128(loadu128(unsafeAddr a))

proc subst(n, id, val: NimNode): NimNode =
  if n.kind in {nnkIdent, nnkSym} and n.eqIdent(id): return val
  result = copyNimNode(n)
  for c in n: result.add subst(c, id, val)

macro unroll*(i: untyped, n: static int, body: untyped): untyped =
  ## Repete `body` com `i` substituído pelas constantes 0..n-1.
  result = newStmtList()
  for k in 0 ..< n:
    result.add subst(body, i, newLit(k))

proc steps(x, base, body: NimNode, times: int): NimNode =
  result = newStmtList()
  for k in 0 ..< times:
    result.add newBlockStmt(newStmtList(
      newLetStmt(x, infix(base, "+", newLit(32 * k))), copyNimTree(body)))
  result.add infix(base, "+=", newLit(32 * times))

macro vloop*(x: untyped, n: untyped, body: untyped): untyped =
  ## Percorre 0 ..< n de 32 em 32 (o último passo pode ultrapassar n). Oito
  ## passos por volta diluem o controle do laço.
  let base = genSym(nskVar, "base")
  let lim = genSym(nskLet, "lim")
  let wide = steps(x, base, body, 8)
  let single = steps(x, base, body, 1)
  result = quote do:
    block:
      let `lim` = `n`
      var `base` = 0
      while `base` + 224 < `lim`:
        `wide`
      while `base` < `lim`:
        `single`
