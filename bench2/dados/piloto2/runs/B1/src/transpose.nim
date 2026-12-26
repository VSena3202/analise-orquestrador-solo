## Transposicao 32x32 bytes em AVX2: 2 grupos independentes (colunas 0..15 e
## 16..31), cada um com 16 registradores (linha i na metade baixa, i+16 na alta)
## e 4 estagios de unpack, em ordem de profundidade para quase nao haver spill.
## Custo medido por bloco de 1024 bytes: ~250 Ir com um lado de stride constante,
## ~325 Ir numa proc noinline com os dois strides variaveis.
import simd

template carrega(lo, hi: pointer): M256i =
  mm256_inserti128_si256(mm256_castsi128_si256(mm_loadu_si128(lo)), mm_loadu_si128(hi), 1)

# Ordem em profundidade, por metades de 8 linhas: no maximo ~17 valores vivos.
template grupo(linha, saida: untyped, col: int) =
  block:
    let a0 = carrega(linha(0, col), linha(16, col))
    let a1 = carrega(linha(1, col), linha(17, col))
    let b0 = mm256_unpacklo_epi8(a0, a1)
    let b8 = mm256_unpackhi_epi8(a0, a1)
    let a2 = carrega(linha(2, col), linha(18, col))
    let a3 = carrega(linha(3, col), linha(19, col))
    let b1 = mm256_unpacklo_epi8(a2, a3)
    let b9 = mm256_unpackhi_epi8(a2, a3)
    let a4 = carrega(linha(4, col), linha(20, col))
    let a5 = carrega(linha(5, col), linha(21, col))
    let b2 = mm256_unpacklo_epi8(a4, a5)
    let b10 = mm256_unpackhi_epi8(a4, a5)
    let a6 = carrega(linha(6, col), linha(22, col))
    let a7 = carrega(linha(7, col), linha(23, col))
    let b3 = mm256_unpacklo_epi8(a6, a7)
    let b11 = mm256_unpackhi_epi8(a6, a7)
    let c0 = mm256_unpacklo_epi16(b0, b1)
    let c8 = mm256_unpackhi_epi16(b0, b1)
    let c1 = mm256_unpacklo_epi16(b2, b3)
    let c9 = mm256_unpackhi_epi16(b2, b3)
    let c4 = mm256_unpacklo_epi16(b8, b9)
    let c12 = mm256_unpackhi_epi16(b8, b9)
    let c5 = mm256_unpacklo_epi16(b10, b11)
    let c13 = mm256_unpackhi_epi16(b10, b11)
    let d0 = mm256_unpacklo_epi32(c0, c1)
    let d8 = mm256_unpackhi_epi32(c0, c1)
    let d2 = mm256_unpacklo_epi32(c4, c5)
    let d10 = mm256_unpackhi_epi32(c4, c5)
    let d4 = mm256_unpacklo_epi32(c8, c9)
    let d12 = mm256_unpackhi_epi32(c8, c9)
    let d6 = mm256_unpacklo_epi32(c12, c13)
    let d14 = mm256_unpackhi_epi32(c12, c13)
    let a8 = carrega(linha(8, col), linha(24, col))
    let a9 = carrega(linha(9, col), linha(25, col))
    let b4 = mm256_unpacklo_epi8(a8, a9)
    let b12 = mm256_unpackhi_epi8(a8, a9)
    let a10 = carrega(linha(10, col), linha(26, col))
    let a11 = carrega(linha(11, col), linha(27, col))
    let b5 = mm256_unpacklo_epi8(a10, a11)
    let b13 = mm256_unpackhi_epi8(a10, a11)
    let a12 = carrega(linha(12, col), linha(28, col))
    let a13 = carrega(linha(13, col), linha(29, col))
    let b6 = mm256_unpacklo_epi8(a12, a13)
    let b14 = mm256_unpackhi_epi8(a12, a13)
    let a14 = carrega(linha(14, col), linha(30, col))
    let a15 = carrega(linha(15, col), linha(31, col))
    let b7 = mm256_unpacklo_epi8(a14, a15)
    let b15 = mm256_unpackhi_epi8(a14, a15)
    let c2 = mm256_unpacklo_epi16(b4, b5)
    let c10 = mm256_unpackhi_epi16(b4, b5)
    let c3 = mm256_unpacklo_epi16(b6, b7)
    let c11 = mm256_unpackhi_epi16(b6, b7)
    let c6 = mm256_unpacklo_epi16(b12, b13)
    let c14 = mm256_unpackhi_epi16(b12, b13)
    let c7 = mm256_unpacklo_epi16(b14, b15)
    let c15 = mm256_unpackhi_epi16(b14, b15)
    let d1 = mm256_unpacklo_epi32(c2, c3)
    let d9 = mm256_unpackhi_epi32(c2, c3)
    let d3 = mm256_unpacklo_epi32(c6, c7)
    let d11 = mm256_unpackhi_epi32(c6, c7)
    let d5 = mm256_unpacklo_epi32(c10, c11)
    let d13 = mm256_unpackhi_epi32(c10, c11)
    let d7 = mm256_unpacklo_epi32(c14, c15)
    let d15 = mm256_unpackhi_epi32(c14, c15)
    let e0 = mm256_unpacklo_epi64(d0, d1)
    mm256_storeu_si256(saida(col + 0), e0)
    let e8 = mm256_unpackhi_epi64(d0, d1)
    mm256_storeu_si256(saida(col + 1), e8)
    let e1 = mm256_unpacklo_epi64(d2, d3)
    mm256_storeu_si256(saida(col + 8), e1)
    let e9 = mm256_unpackhi_epi64(d2, d3)
    mm256_storeu_si256(saida(col + 9), e9)
    let e2 = mm256_unpacklo_epi64(d4, d5)
    mm256_storeu_si256(saida(col + 4), e2)
    let e10 = mm256_unpackhi_epi64(d4, d5)
    mm256_storeu_si256(saida(col + 5), e10)
    let e3 = mm256_unpacklo_epi64(d6, d7)
    mm256_storeu_si256(saida(col + 12), e3)
    let e11 = mm256_unpackhi_epi64(d6, d7)
    mm256_storeu_si256(saida(col + 13), e11)
    let e4 = mm256_unpacklo_epi64(d8, d9)
    mm256_storeu_si256(saida(col + 2), e4)
    let e12 = mm256_unpackhi_epi64(d8, d9)
    mm256_storeu_si256(saida(col + 3), e12)
    let e5 = mm256_unpacklo_epi64(d10, d11)
    mm256_storeu_si256(saida(col + 10), e5)
    let e13 = mm256_unpackhi_epi64(d10, d11)
    mm256_storeu_si256(saida(col + 11), e13)
    let e6 = mm256_unpacklo_epi64(d12, d13)
    mm256_storeu_si256(saida(col + 6), e6)
    let e14 = mm256_unpackhi_epi64(d12, d13)
    mm256_storeu_si256(saida(col + 7), e14)
    let e7 = mm256_unpacklo_epi64(d14, d15)
    mm256_storeu_si256(saida(col + 14), e7)
    let e15 = mm256_unpackhi_epi64(d14, d15)
    mm256_storeu_si256(saida(col + 15), e15)

template bases(b0, b1, b2, b3, b4, b5, b6, b7, ender, st, st3: untyped,
               origem, passo: int) =
  ## Uma base a cada 4 linhas: os enderecos saem em base+indice*escala.
  let st = passo
  let st3 = st * 3
  let b0 = origem
  let b1 = b0 + st * 4
  let b2 = b0 + st * 8
  let b3 = b1 + st * 8
  let b4 = b0 + st * 16
  let b5 = b1 + st * 16
  let b6 = b2 + st * 16
  let b7 = b3 + st * 16
  template ender(i: int): int =
    (when i div 4 == 0: b0
     elif i div 4 == 1: b1
     elif i div 4 == 2: b2
     elif i div 4 == 3: b3
     elif i div 4 == 4: b4
     elif i div 4 == 5: b5
     elif i div 4 == 6: b6
     else: b7) +
    (when i mod 4 == 0: 0
     elif i mod 4 == 1: st
     elif i mod 4 == 2: st * 2
     else: st3)

template transpose32*(src: pointer, srcStride: int, dst: pointer, dstStride: int) =
  ## dst[j*dstStride + i] = src[i*srcStride + j], 0 <= i,j < 32. Strides
  ## arbitrarios (inclusive enviesados, ex. (W+1)-1); sem exigencia de alinhamento.
  ## src e dst nao podem se sobrepor.
  # Template (e nao proc) para o stride constante do lado transposto virar imediato.
  block:
    bases(p0, p1, p2, p3, p4, p5, p6, p7, emSrc, st, st3, cast[int](src), srcStride)
    bases(r0, r1, r2, r3, r4, r5, r6, r7, emDst, ds, ds3, cast[int](dst), dstStride)
    template linha(i, col: int): pointer = cast[pointer](emSrc(i) + col)
    template saida(i: int): pointer = cast[pointer](emDst(i))
    grupo(linha, saida, 0)
    grupo(linha, saida, 16)

proc transpose32Linhas*(linhas: ptr array[32, pointer], coluna: int,
                        dst: pointer, dstStride: int) {.inline.} =
  ## dst[j*dstStride + i] = linhas[i][coluna + j]
  bases(r0, r1, r2, r3, r4, r5, r6, r7, emDst, ds, ds3, cast[int](dst), dstStride)
  template linha(i, col: int): pointer = cast[pointer](cast[int](linhas[i]) + coluna + col)
  template saida(i: int): pointer = cast[pointer](emDst(i))
  grupo(linha, saida, 0)
  grupo(linha, saida, 16)
