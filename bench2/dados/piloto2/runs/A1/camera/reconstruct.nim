## Operação 1: reconstrução de linhas.
##
## Frente de onda: 32 linhas avançam juntas, a linha k atrasada k colunas em
## relação à primeira. No instante t a faixa k calcula o pixel x = t - k, cujos
## vizinhos A, B e C saíram nos instantes t-1, t-1 e t-2. Assim até o filtro 4,
## serial dentro da linha, rende 32 pixels por passo. Os filtros das 32 linhas
## são misturados por máscaras.
import simd, bio
{.localPassC: "-mavx2".}

const
  lanes = 32
  chunk = 4 * lanes              ## linhas por leitura
  stride = maxSide + 128         ## constante: endereços viram deslocamentos
  inStart = 64
  outStart = inStart + chunk * stride + 64

var
  zeroRow: array[maxSide + 128, uint8]
  started: array[64, uint8]      ## 32 bytes FF seguidos de 32 zeros
  res, rec: array[16, V]

# Atrasar cada linha uma coluna equivale a percorrer a memória com passo stride-1.
proc loadResiduals(src: pointer) {.inline.} =
  var c {.noinit.}: array[16, V]
  template row(k: int): V = pairLoad(at(src, k * (stride - 1)), 16 * (stride - 1))
  transpose16(row, c)
  unroll(i, 16): store(addr res[i], c[i])

proc storePixels(dst: pointer) {.inline.} =
  var c {.noinit.}: array[16, V]
  template col(k: int): V = loadOnce(addr rec[k])  # evita cópias extras na pilha
  transpose16(col, c)
  unroll(i, 16): pairStore(at(dst, i * (stride - 1)), 16 * (stride - 1), c[i])

proc group[avg, paeth: static bool](src, dst, above: pointer,
    steps: int, ma, mb, m3, m4: V) =
  let one3 = m3 and set8(1)
  var
    a = zero()                   # vizinhos à esquerda
    c = zero()                   # vizinhos na diagonal
    t = 0
  while t < steps:
    loadResiduals(at(src, t))
    if t < lanes:                # colunas negativas valem zero
      for i in 0 ..< 16:
        store(addr res[i], load(addr res[i]) and load(addr started[31 - t - i]))
    unroll(i, 16):
      # B da faixa k é a saída anterior da faixa k-1; a faixa 0 lê o grupo acima
      let b = alignr(a, perm2(a, load(at(above, t + i - 15)), 0x02), 15)
      let am = a and ma
      let bm = b and mb
      when paeth:
        # Com lo<=hi os vizinhos A e B, u = hi-c é a distância a lo e v = c-lo
        # a distância a hi; C vence só se |u-v| < min(u,v). Se C está fora de
        # [lo,hi], u ou v satura em zero e a escolha continua exata.
        let
          cm = c and m4
          lo = min8(am, bm)
          hi = max8(am, bm)
          u = subs8(hi, cm)
          v = subs8(cm, lo)
          m = min8(u, v)
          d = sub8(max8(u, v), m)
          side = blend(hi, lo, eq8(m, u))
        var p = blend(cm, side, eq8(max8(d, m), d))
      else:
        var p = am or bm
      when avg:                  # avg8 arredonda para cima; corrige para piso
        p = blend(p, avg8(a, b), m3)
        p = sub8(p, (a xor b) and one3)
      a = add8(p, load(addr res[i]))
      c = b
      store(addr rec[i], a)
    storePixels(at(dst, t))
    t += 16

proc reconstruct*(w, h: int) =
  flushOut()
  for i in 0 ..< 32: started[i] = 255
  let
    src0 = addr arena[inStart]
    dst0 = addr arena[outStart]
  var
    above: pointer = addr zeroRow[16]
    y = 0
  while y < h:
    let rows = min(chunk, h - y)
    readRows(src0, stride, w + 1, rows)
    var g = 0
    while g < rows:
      let
        n = min(lanes, rows - g)
        src = at(src0, g * stride)
        dst = at(dst0, g * stride)
      var kinds {.noinit.}: array[lanes, uint8]
      store(addr kinds[0], zero())
      for k in 0 ..< n: kinds[k] = cast[Bytes](src)[k * stride]
      let
        f = load(addr kinds[0])
        m3 = eq8(f, set8(3))
        m4 = eq8(f, set8(4))
        ma = eq8(f, set8(1)) or m4
        mb = eq8(f, set8(2)) or m4
        first = at(src, 1)
        steps = w + n - 1
      template run(p, q: static bool) =
        group[p, q](first, dst, above, steps, ma, mb, m3, m4)
      if any(m4):
        if any(m3): run(true, true) else: run(false, true)
      else:
        if any(m3): run(true, false) else: run(false, false)
      above = at(dst, (n - 1) * stride)
      g += lanes
    writeRows(dst0, stride, w, rows)
    y += rows
