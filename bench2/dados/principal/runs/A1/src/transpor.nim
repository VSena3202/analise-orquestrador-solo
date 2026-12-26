## Transposição de bytes entre linhas da imagem e vetores de 32 faixas,
## em que a faixa k de um vetor pertence à linha k do grupo.
import simd

{.push raises: [].}

type
  Quadro* = array[32, V]      ## 4 fatias de linhas x 8 grupos de 4 colunas
  Indices* = array[4, array[8, int32]]

const Ordem = [0, 1, 2, 3, 16, 17, 18, 19]

proc define*(ix: var Indices, k: int, off: int) {.inline.} =
  ## Deslocamento da linha k em relação à base das leituras.
  let j = k and 15
  ix[j shr 2][(j and 3) + (k shr 4) * 4] = int32(off)

template coluna4*(base, i0, i1, i2, i3, sh, v0, v1, v2, v3: untyped) =
  ## v0..v3 recebem quatro colunas consecutivas de 32 linhas.
  let ones = eqb(sh, sh)
  let a = shufb(gather(base, i0, ones), sh)
  let b = shufb(gather(base, i1, ones), sh)
  let c = shufb(gather(base, i2, ones), sh)
  let d = shufb(gather(base, i3, ones), sh)
  let ab0 = unlod(a, b)
  let ab1 = unhid(a, b)
  let cd0 = unlod(c, d)
  let cd1 = unhid(c, d)
  let v0 = unloq(ab0, cd0)
  let v1 = unhiq(ab0, cd0)
  let v2 = unloq(ab1, cd1)
  let v3 = unhiq(ab1, cd1)

template porColuna*(): V =
  setr(0x0C080400, 0x0D090501, 0x0E0A0602, 0x0F0B0703,
       0x0C080400, 0x0D090501, 0x0E0A0602, 0x0F0B0703)

template guarda4*(q: var Quadro, g: int, d0, d1, d2, d3: V) =
  ## Primeiras etapas da volta: quatro colunas do grupo g (0..7).
  let t0 = unlob(d0, d1)
  let t1 = unhib(d0, d1)
  let t2 = unlob(d2, d3)
  let t3 = unhib(d2, d3)
  st(addr q[g], unlow(t0, t2))
  st(addr q[8 + g], unhiw(t0, t2))
  st(addr q[16 + g], unlow(t1, t3))
  st(addr q[24 + g], unhiw(t1, t3))

template linhas*(q: var Quadro, v: int, put: untyped) =
  ## Últimas etapas: chama put(k, vetor) para as linhas 4v..4v+3 e 4v+16..4v+19.
  block:
    template meio(g: int, r0, r1, r2, r3: untyped) =
      let a0 = ld(addr q[v * 8 + g])
      let a2 = ld(addr q[v * 8 + g + 2])
      let l0 = unlod(a0, ld(addr q[v * 8 + g + 1]))
      let h0 = unhid(a0, ld(addr q[v * 8 + g + 1]))
      let l1 = unlod(a2, ld(addr q[v * 8 + g + 3]))
      let h1 = unhid(a2, ld(addr q[v * 8 + g + 3]))
      let r0 = unloq(l0, l1)
      let r1 = unhiq(l0, l1)
      let r2 = unloq(h0, h1)
      let r3 = unhiq(h0, h1)
    meio(0, x0, x1, x2, x3)
    meio(4, y0, y1, y2, y3)
    put(4 * v, perm2(x0, y0, 0x20))
    put(4 * v + 1, perm2(x1, y1, 0x20))
    put(4 * v + 2, perm2(x2, y2, 0x20))
    put(4 * v + 3, perm2(x3, y3, 0x20))
    put(4 * v + 16, perm2(x0, y0, 0x31))
    put(4 * v + 17, perm2(x1, y1, 0x31))
    put(4 * v + 18, perm2(x2, y2, 0x31))
    put(4 * v + 19, perm2(x3, y3, 0x31))
