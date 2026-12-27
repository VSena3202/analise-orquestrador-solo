## Rotinas vetoriais comuns: cópia, preenchimento e transposição de ladrilhos
## de 32 linhas por 16 colunas.
import simd

# Só os procedimentos marcados usam AVX2; main.nim confere a CPU antes.
{.pragma: avx2, raises: [], codegenDecl: "__attribute__((target(\"avx2\"), noinline)) $# $#$#".}

proc copyVec*(dst, src: Bytes, n: int) {.avx2.} =
  ## Copia n bytes em ordem crescente (aceita dst < src sobrepostos) e pode
  ## passar até 31. Substitui memmove, que em blocos grandes usa rep movsb.
  vloop(x, n): st(dst, x, ld(src, x))

proc fillVec*(dst: Bytes, value, n: int) {.avx2.} =
  ## Preenche n bytes, podendo passar até 31.
  let v = set1b(cint(value))
  vloop(x, n): st(dst, x, v)

type
  Lanes* = ptr array[32, int] # endereço da coluna 0 de cada linha (menos a
                              # defasagem dela, se houver)

template at*(lanes: Lanes, i, x: int): Bytes = cast[Bytes](lanes[i] + x)

template shuffle4(a: untyped) =
  # Quatro intercalações perfeitas transpõem 16x16 em cada metade.
  var b1 {.noinit.}, b2 {.noinit.}, b3 {.noinit.}: array[16, V]
  unroll(i, 8):
    b1[2*i] = unpacklob(a[i], a[i+8])
    b1[2*i+1] = unpackhib(a[i], a[i+8])
  unroll(i, 8):
    b2[2*i] = unpacklob(b1[i], b1[i+8])
    b2[2*i+1] = unpackhib(b1[i], b1[i+8])
  unroll(i, 8):
    b3[2*i] = unpacklob(b2[i], b2[i+8])
    b3[2*i+1] = unpackhib(b2[i], b2[i+8])
  unroll(i, 8):
    a[2*i] = unpacklob(b3[i], b3[i+8])
    a[2*i+1] = unpackhib(b3[i], b3[i+8])

proc saveHeads(rows, heads: Bytes, w: int) {.avx2.} =
  for i in 0 ..< 32:
    let (a, b) = (ld(rows, i * w), ld(rows, i * w + 32))
    st(heads, 64 * i, a)
    st(heads, 64 * i + 32, b)

proc restoreHeads(rows, heads: Bytes, w: int) {.avx2.} =
  for i in 0 ..< 32:
    let (a, b) = (ld(heads, 64 * i), ld(heads, 64 * i + 32))
    st(rows, i * w, a)
    st(rows, i * w + 32, b)

proc gather*(src: Lanes, t: int, res: Bytes) {.avx2.} =
  ## res[k], faixa i = src[i][t + k]: 16 passos de 32 linhas.
  var m {.noinit.}: array[16, V]
  unroll(i, 16): m[i] = ld2x16(src.at(i, t), src.at(i + 16, t))
  shuffle4(m)
  unroll(i, 16): st(res, i * 32, m[i])

proc scatter*(rec: Bytes, dst: Lanes, t: int) {.avx2.} =
  ## Inverso de gather.
  var m {.noinit.}: array[16, V]
  unroll(i, 16): m[i] = ld(rec, i * 32)
  shuffle4(m)
  unroll(i, 16): st2x16(dst.at(i, t), dst.at(i + 16, t), m[i])

proc scatterNot*(rec: Bytes, dst: Lanes, t: int) {.avx2.} =
  ## Inverso de gather com complemento dos valores.
  let ones = set1b(-1)
  var m {.noinit.}: array[16, V]
  unroll(i, 16): m[i] = vxor(ones, ld(rec, i * 32))
  shuffle4(m)
  unroll(i, 16): st2x16(dst.at(i, t), dst.at(i + 16, t), m[i])
