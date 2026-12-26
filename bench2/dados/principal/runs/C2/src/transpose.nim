## Transposição 32 linhas × 16 colunas de bytes em duas metades de dois estágios.
##
## Cada registrador leva 4 linhas consecutivas na metade baixa e as 4 linhas 16
## posições abaixo na alta. Entre as metades os dados ficam em blocos de 512
## bytes com 16 vetores. Trabalhar em grupos de 4+4 linhas mantém os oito
## ponteiros em registradores durante toda a largura.
import simd

template quad8*(r0, r1, r2, r3: V; emit: untyped) =
  ## Estágios de 8 e 16 bits: emit(j, v), j em 0..3.
  let ta0 = lo8(r0, r1)
  let ta1 = hi8(r0, r1)
  let ta2 = lo8(r2, r3)
  let ta3 = hi8(r2, r3)
  emit(0, lo16(ta0, ta2))
  emit(1, hi16(ta0, ta2))
  emit(2, lo16(ta1, ta3))
  emit(3, hi16(ta1, ta3))

template quad32*(at: untyped; emit: untyped) =
  ## Estágios de 32 e 64 bits sobre os vetores nos endereços at(0..3).
  let tg0 = ld(at(0))
  let tg2 = ld(at(2))
  let tc0 = lo32(tg0, ld(at(1)))
  let tc1 = hi32(tg0, ld(at(1)))
  let tc2 = lo32(tg2, ld(at(3)))
  let tc3 = hi32(tg2, ld(at(3)))
  emit(0, lo64(tc0, tc2))
  emit(1, hi64(tc0, tc2))
  emit(2, lo64(tc1, tc3))
  emit(3, hi64(tc1, tc3))

proc gatherHalf*(ptrs: ptr array[32, int]; x0, x1, dst: int) {.noinline.} =
  ## Primeira metade: linhas -> blocos. Colunas [x0, x1), múltiplo de 16.
  for g in 0 .. 3:
    let
      p0 = ptrs[4 * g]
      p1 = ptrs[4 * g + 1]
      p2 = ptrs[4 * g + 2]
      p3 = ptrs[4 * g + 3]
      q0 = ptrs[4 * g + 16]
      q1 = ptrs[4 * g + 17]
      q2 = ptrs[4 * g + 18]
      q3 = ptrs[4 * g + 19]
    var d = dst + 32 * g
    var x = x0
    while x < x1:
      template put(j: int; v: V) = st(d + 128 * j, v)
      quad8(ld2(p0 + x, q0 + x), ld2(p1 + x, q1 + x), ld2(p2 + x, q2 + x), ld2(p3 + x, q3 + x), put)
      d += 512
      x += 16

proc scatterHalf*(src: int; ptrs: ptr array[32, int]; x0, x1: int) {.noinline.} =
  ## Última metade: blocos -> linhas.
  for g in 0 .. 3:
    let
      p0 = ptrs[4 * g]
      p1 = ptrs[4 * g + 1]
      p2 = ptrs[4 * g + 2]
      p3 = ptrs[4 * g + 3]
      q0 = ptrs[4 * g + 16]
      q1 = ptrs[4 * g + 17]
      q2 = ptrs[4 * g + 18]
      q3 = ptrs[4 * g + 19]
    var s = src + 32 * g
    var x = x0
    while x < x1:
      template at(j: int): int = s + 128 * j
      template put(j: int; v: V) =
        let w = v
        st0((when j == 0: p0 elif j == 1: p1 elif j == 2: p2 else: p3) + x, w)
        st1((when j == 0: q0 elif j == 1: q1 elif j == 2: q2 else: q3) + x, w)
      quad32(at, put)
      s += 512
      x += 16
