## Ligação mínima às intrínsecas AVX2/FMA do compilador (cabeçalho do próprio GCC).
{.push raises: [].}

type
  V* {.importc: "__m256i", header: "<immintrin.h>", bycopy.} = object
  X* {.importc: "__m128i", header: "<immintrin.h>", bycopy.} = object
  F* {.importc: "__m256", header: "<immintrin.h>", bycopy.} = object
  P8* = ptr UncheckedArray[uint8]

{.push header: "<immintrin.h>", nodecl.}
proc rawLoad(p: ptr V): V {.importc: "_mm256_loadu_si256".}
proc rawStore(p: ptr V, v: V) {.importc: "_mm256_storeu_si256".}
proc zero*(): V {.importc: "_mm256_setzero_si256".}
proc set8*(a: int8): V {.importc: "_mm256_set1_epi8".}
proc set16*(a: int16): V {.importc: "_mm256_set1_epi16".}
proc set32*(a: int32): V {.importc: "_mm256_set1_epi32".}
proc add8*(a, b: V): V {.importc: "_mm256_add_epi8".}
proc sub8*(a, b: V): V {.importc: "_mm256_sub_epi8".}
proc addsu8*(a, b: V): V {.importc: "_mm256_adds_epu8".}
proc subsu8*(a, b: V): V {.importc: "_mm256_subs_epu8".}
proc maxu8*(a, b: V): V {.importc: "_mm256_max_epu8".}
proc minu8*(a, b: V): V {.importc: "_mm256_min_epu8".}
proc avgu8*(a, b: V): V {.importc: "_mm256_avg_epu8".}
proc eq8*(a, b: V): V {.importc: "_mm256_cmpeq_epi8".}
proc blendv*(a, b, m: V): V {.importc: "_mm256_blendv_epi8".}
proc vand*(a, b: V): V {.importc: "_mm256_and_si256".}
proc vor*(a, b: V): V {.importc: "_mm256_or_si256".}
proc vxor*(a, b: V): V {.importc: "_mm256_xor_si256".}
proc vandnot*(a, b: V): V {.importc: "_mm256_andnot_si256".}
proc shuf8*(a, b: V): V {.importc: "_mm256_shuffle_epi8".}
proc unpacklo8*(a, b: V): V {.importc: "_mm256_unpacklo_epi8".}
proc unpackhi8*(a, b: V): V {.importc: "_mm256_unpackhi_epi8".}
proc unpacklo16*(a, b: V): V {.importc: "_mm256_unpacklo_epi16".}
proc unpackhi16*(a, b: V): V {.importc: "_mm256_unpackhi_epi16".}
proc unpacklo32*(a, b: V): V {.importc: "_mm256_unpacklo_epi32".}
proc unpackhi32*(a, b: V): V {.importc: "_mm256_unpackhi_epi32".}
proc unpacklo64*(a, b: V): V {.importc: "_mm256_unpacklo_epi64".}
proc unpackhi64*(a, b: V): V {.importc: "_mm256_unpackhi_epi64".}
proc add16*(a, b: V): V {.importc: "_mm256_add_epi16".}
proc sub16*(a, b: V): V {.importc: "_mm256_sub_epi16".}
proc abs16*(a: V): V {.importc: "_mm256_abs_epi16".}
proc max16*(a, b: V): V {.importc: "_mm256_max_epi16".}
proc mulhiu16*(a, b: V): V {.importc: "_mm256_mulhi_epu16".}
proc mullo16*(a, b: V): V {.importc: "_mm256_mullo_epi16".}
proc maddubs*(a, b: V): V {.importc: "_mm256_maddubs_epi16".}
proc madd16*(a, b: V): V {.importc: "_mm256_madd_epi16".}
proc add32*(a, b: V): V {.importc: "_mm256_add_epi32".}
proc sub32*(a, b: V): V {.importc: "_mm256_sub_epi32".}
proc packus16*(a, b: V): V {.importc: "_mm256_packus_epi16".}
proc packs16*(a, b: V): V {.importc: "_mm256_packs_epi16".}
proc packs32*(a, b: V): V {.importc: "_mm256_packs_epi32".}
proc packus32*(a, b: V): V {.importc: "_mm256_packus_epi32".}
proc cvtF*(a: V): F {.importc: "_mm256_cvtepi32_ps".}
proc truncI*(a: F): V {.importc: "_mm256_cvttps_epi32".}
proc setF*(a: cfloat): F {.importc: "_mm256_set1_ps".}
proc mulF*(a, b: F): F {.importc: "_mm256_mul_ps".}
proc divF*(a, b: F): F {.importc: "_mm256_div_ps".}
proc fmaF*(a, b, c: F): F {.importc: "_mm256_fmadd_ps".}
proc rawLoadF(p: ptr cfloat): F {.importc: "_mm256_loadu_ps".}
proc rawStoreF(p: ptr cfloat, v: F) {.importc: "_mm256_storeu_ps".}
proc rawLoad128(p: ptr X): X {.importc: "_mm_loadu_si128".}
proc widen8*(a: X): V {.importc: "_mm256_cvtepu8_epi16".}
proc mmAlignr(a, b: V, n: cint): V {.importc: "_mm256_alignr_epi8".}
proc mmPerm128(a, b: V, n: cint): V {.importc: "_mm256_permute2x128_si256".}
proc mmPerm64(a: V, n: cint): V {.importc: "_mm256_permute4x64_epi64".}
proc mmSlli(a: V, n: cint): V {.importc: "_mm256_slli_si256".}
proc mmSad(a, b: V, n: cint): V {.importc: "_mm256_mpsadbw_epu8".}
proc mmGather(src: V, p: ptr cint, idx, mask: V, scale: cint): V {.
  importc: "_mm256_mask_i32gather_epi32".}
{.pop.}

template alignr*(a, b: V, n: static int): V = mmAlignr(a, b, cint(n))
template perm128*(a, b: V, n: static int): V = mmPerm128(a, b, cint(n))
template perm64*(a: V, n: static int): V = mmPerm64(a, cint(n))
template shl128*(a: V, n: static int): V = mmSlli(a, cint(n))
template sad4*(a, b: V, n: static int): V = mmSad(a, b, cint(n))

template `+!`*(p: P8, n: int): P8 = cast[P8](cast[int](p) + n)
template load*(p: P8, off: int): V = rawLoad(cast[ptr V](cast[int](p) + off))
template store*(p: P8, off: int, v: V) = rawStore(cast[ptr V](cast[int](p) + off), v)
template loadF*(p: P8, off: int): F = rawLoadF(cast[ptr cfloat](cast[int](p) + off))
template storeF*(p: P8, off: int, v: F) = rawStoreF(cast[ptr cfloat](cast[int](p) + off), v)
template widen*(p: P8, off: int): V = widen8(rawLoad128(cast[ptr X](cast[int](p) + off)))
template gather*(p: P8, off: int, idx: V): V =
  ## Oito palavras de 32 bits em p + off + idx[i] (bytes).
  mmGather(zero(), cast[ptr cint](cast[int](p) + off), idx, set32(-1), 1)

template loadC*(a: untyped): V =
  ## Carrega uma tabela constante de pelo menos 32 bytes.
  rawLoad(cast[ptr V](unsafeAddr a[0]))

func roundUp*(n, m: int): int {.inline.} = (n + m - 1) and not (m - 1)

proc copyRow*(dst, src: P8, n: int) =
  ## Copia n bytes em blocos de 32; pode tocar até 31 bytes além de n.
  var i = 0
  while i < n:
    store(dst, i, load(src, i))
    i += 32

proc fillRow*(dst: P8, v: int8, n: int) =
  ## Preenche n bytes em blocos de 32; pode tocar até 31 bytes além de n.
  let c = set8(v)
  var i = 0
  while i < n:
    store(dst, i, c)
    i += 32

# ---- Transposição de ladrilhos de 32 linhas -------------------------------

const
  quadShuf: array[32, uint8] = [
    0'u8, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15,
    0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15]
  tmpIdx: array[8, int32] = [0'i32, 128, 256, 384, 512, 640, 768, 896]

type
  GatherIdx* = array[32, int32]   ## deslocamento em bytes de cada linha
  Tile* {.align: 32.} = array[1024, uint8]

func slotOf(row: int): int {.inline.} =
  ## Posição da linha no vetor de índices: gather k, metade L, elemento b.
  ((row and 15) shr 2) * 8 + (row shr 4) * 4 + (row and 3)

template setRow*(g: var GatherIdx, row, off: int) =
  g[slotOf(row)] = int32(off)

template gatherCols*(base: P8, off: int, i0, i1, i2, i3: V, c0, c1, c2, c3: untyped) =
  ## Lê quatro colunas consecutivas de 32 linhas; byte i de cada vetor = linha i.
  let
    q = loadC(quadShuf)
    g0 = shuf8(gather(base, off, i0), q)
    g1 = shuf8(gather(base, off, i1), q)
    g2 = shuf8(gather(base, off, i2), q)
    g3 = shuf8(gather(base, off, i3), q)
    l01 = unpacklo32(g0, g1)
    h01 = unpackhi32(g0, g1)
    l23 = unpacklo32(g2, g3)
    h23 = unpackhi32(g2, g3)
    c0 = unpacklo64(l01, l23)
    c1 = unpackhi64(l01, l23)
    c2 = unpacklo64(h01, h23)
    c3 = unpackhi64(h01, h23)

template putCols*(tmp: P8, group: int, v0, v1, v2, v3: V) =
  ## Guarda quatro colunas no ladrilho intermediário, já em quartetos por linha.
  block:
    let
      a = unpacklo8(v0, v1)
      b = unpackhi8(v0, v1)
      c = unpacklo8(v2, v3)
      d = unpackhi8(v2, v3)
    store(tmp, group * 128, unpacklo16(a, c))
    store(tmp, group * 128 + 32, unpackhi16(a, c))
    store(tmp, group * 128 + 64, unpacklo16(b, d))
    store(tmp, group * 128 + 96, unpackhi16(b, d))

func tileOff*(row: int): int {.inline.} =
  ((row and 15) shr 2) * 32 + (row shr 4) * 16 + (row and 3) * 4

template tileRow*(tmp: P8, off: int, idx: V): V = gather(tmp, off, idx)
template tileStride*(): V = loadC(tmpIdx)
{.pop.}

proc mmInsert8(a: X, v: cint, n: cint): X {.importc: "_mm_insert_epi8", header: "<immintrin.h>", nodecl.}
proc mmZero128(): X {.importc: "_mm_setzero_si128", header: "<immintrin.h>", nodecl.}
proc mmZext(a: X): V {.importc: "_mm256_zextsi128_si256", header: "<immintrin.h>", nodecl.}
template insertLow*(p: P8, off: int): V =
  ## Vetor nulo, exceto o byte 0 = p[off].
  mmZext(mmInsert8(mmZero128(), cint(p[off]), 0))
