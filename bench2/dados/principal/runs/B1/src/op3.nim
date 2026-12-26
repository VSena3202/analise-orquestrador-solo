## Sobel |Gx|+|Gy| saturado (borda replicada), AVX2.
##
## Com P(x,y) = p(x,y)+p(x+1,y) e B(x,y) = P(x,y)+P(x,y+1):
##   S1 = B(x,y) - B(x-1,y-1);  S2 = B(x,y-1) - B(x-1,y)
##   saída = min(255, 2*max(|S1|,|S2|))
## Cada vetor cobre 32 pixels; B é separado em palavras de x par (e) e ímpar (o).
## As linhas B ímpares ficam em memória: B(x-1) dos pares é lido 2 bytes antes,
## direto como operando do vpsubw.
##
## E/S: um iovec por linha, montado uma vez por quadro, para que o custo por
## bloco seja quase constante (leituras/escritas parciais são retomadas).
import std/posix
import io, simd

type IoVec {.importc: "struct iovec", header: "<sys/uio.h>".} = object
  iov_base: pointer
  iov_len: csize_t

proc readv(fd: cint, iov: ptr IoVec, cnt: cint): int {.importc, header: "<sys/uio.h>".}
proc writev(fd: cint, iov: ptr IoVec, cnt: cint): int {.importc, header: "<sys/uio.h>".}

const
  S = 2112          # passo das linhas (pixels e palavras), múltiplo de 64
  BlockRows = 24    # linhas por readv/writev (múltiplo de Group)
  Group = 8         # linhas de saída por passada
  InOff = 0
  OutOff = InOff + (BlockRows + 1) * S
  LineOff = OutOff + (BlockRows + 1) * S + 64  # Bo: BlockRows+2 linhas, com [-1]
  PeOff = LineOff + (BlockRows + 2) * S        # estado entre passadas
  PoOff = PeOff + S
  BeOff = PoOff + S
  Total = BeOff + S

template load(p: uint): M256i = mm256_loadu_si256(cast[pointer](p))
template store(p: uint, v: M256i) = mm256_storeu_si256(cast[pointer](p), v)
template byteAt(p: uint): uint8 = cast[ptr uint8](p)[]
template wordAt(p: uint): uint16 = cast[ptr uint16](p)[]

type Iovs = array[BlockRows + 1, IoVec]

proc transfer(writing: bool, iov: var Iovs, rows, w: int) =
  ## Transfere as `rows` primeiras linhas; qualquer erro ou EOF encerra.
  var first = 0
  while first < rows:
    let k = if writing: writev(1, addr iov[first], cint(rows - first))
            else: readv(0, addr iov[first], cint(rows - first))
    if k > 0:
      if first == 0 and k == rows * w: return  # caso comum: nada a ajustar
      var done = csize_t(k)
      while first < rows and done >= iov[first].iov_len:
        done -= iov[first].iov_len
        # restaura a entrada para o próximo bloco
        let cut = csize_t(w) - iov[first].iov_len
        iov[first].iov_base = cast[pointer](cast[uint](iov[first].iov_base) - uint(cut))
        iov[first].iov_len = csize_t(w)
        inc first
      if done > 0:
        iov[first].iov_base = cast[pointer](cast[uint](iov[first].iov_base) + uint(done))
        iov[first].iov_len -= done
    elif k == 0 or errno != EINTR: quit(1)

proc group[K: static int](src, dst, mem, line: uint, w: int) =
  ## Consome K linhas novas em `src` e produz K linhas de saída em `dst`.
  # coluna x = -1 de cada linha B: 2*(p(0,y)+p(0,y+1))
  var prev = uint(wordAt(line - 2)) # B(-1) da linha anterior
  var p0 = uint(wordAt(mem + uint(BeOff) + uint(S - 2)))  # p(0) da última linha lida
  for k in 0 ..< K:
    let c = uint(byteAt(src + uint(k * S)))
    prev = 2 * (p0 + c)
    wordAt(line + uint((k + 1) * S) - 2) = uint16(prev)
    p0 = c

  let
    ones = mm256_set1_epi8(1)
    inter = mm256_setr_epi8(0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15,
                            0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15)
  var x = 0'u
  let last = uint(w)
  while x < last:
    var
      pe = load(mem + uint(PeOff) + x)
      po = load(mem + uint(PoOff) + x)
      be = load(mem + uint(BeOff) + x)

    template row(k: static int) =
      block:
        let
          ne = mm256_maddubs_epi16(load(src + uint(k * S) + x), ones)
          no = mm256_maddubs_epi16(load(src + uint(k * S + 1) + x), ones)
          ce = mm256_add_epi16(pe, ne)
          co = mm256_add_epi16(po, no)
          up = line + uint(k * S) + x
          cur = line + uint((k + 1) * S) + x
        store(cur, co)
        let
          me = mm256_max_epi16(
            mm256_abs_epi16(mm256_sub_epi16(ce, load(up - 2))),
            mm256_abs_epi16(mm256_sub_epi16(be, load(cur - 2))))
          mo = mm256_max_epi16(
            mm256_abs_epi16(mm256_sub_epi16(co, be)),
            mm256_abs_epi16(mm256_sub_epi16(ce, load(up))))
          v = mm256_shuffle_epi8(mm256_packus_epi16(me, mo), inter)
        store(dst + uint(k * S) + x, mm256_adds_epu8(v, v))
        pe = ne
        po = no
        be = ce

    row(0)
    when K >= 2:
      row(1)
    when K >= 4:
      row(2)
      row(3)
    when K >= 8:
      row(4)
      row(5)
      row(6)
      row(7)

    store(mem + uint(PeOff) + x, pe)
    store(mem + uint(PoOff) + x, po)
    store(mem + uint(BeOff) + x, be)
    x += 32

  # a linha K de Bo já é a linha 0 da próxima passada
  wordAt(mem + uint(BeOff) + uint(S - 2)) = uint16(p0)

proc runOp3*(w, h: int) =
  let
    mem = cast[uint](arena(Total))
    src = mem + uint(InOff)
    dst = mem + uint(OutOff)
    line = mem + uint(LineOff)

  var inIov {.noinit.}, outIov {.noinit.}: Iovs
  for i in 0 .. BlockRows:
    inIov[i].iov_base = cast[pointer](src + uint(i * S))
    inIov[i].iov_len = csize_t(w)
    outIov[i].iov_base = cast[pointer](dst + uint(i * S))
    outIov[i].iov_len = csize_t(w)

  template padRows(first, n: int) =
    for i in first ..< first + n:
      let r = src + uint(i * S)
      byteAt(r + uint(w)) = byteAt(r + uint(w - 1))

  # estado inicial: a linha -1 é igual à linha 0
  transfer(false, inIov, 1, w)
  padRows(0, 1)
  block:
    let ones = mm256_set1_epi8(1)
    var x = 0'u
    while x < uint(w):
      let
        e = mm256_maddubs_epi16(load(src + x), ones)
        o = mm256_maddubs_epi16(load(src + x + 1), ones)
      store(mem + uint(PeOff) + x, e)
      store(mem + uint(PoOff) + x, o)
      store(mem + uint(BeOff) + x, mm256_add_epi16(e, e))
      store(line + x, mm256_add_epi16(o, o))
      x += 32
    let c = uint16(byteAt(src))
    wordAt(line - 2) = 4'u16 * c
    wordAt(mem + uint(BeOff) + uint(S - 2)) = c

  var left = h - 1  # linhas ainda por ler
  while true:
    var n = min(left, BlockRows)
    if n > 0:
      transfer(false, inIov, n, w)
      padRows(0, n)
      left -= n
    let final = left == 0
    if final:
      # replica a base; sem linhas novas, a última está no bloco anterior
      let lastRow =
        if n > 0: src + uint((n - 1) * S)
        elif h == 1: src
        else: src + uint((BlockRows - 1) * S)
      copyMem(cast[pointer](src + uint(n * S)), cast[pointer](lastRow), w + 1)
      inc n
    var i = 0
    template run(K: static int) =
      group[K](src + uint(i * S), dst + uint(i * S), mem, line + uint(i * S), w)
      i += K
    while i + Group <= n: run(Group)
    if i + 4 <= n: run(4)
    if i + 2 <= n: run(2)
    if i < n: run(1)
    transfer(true, outIov, n, w)
    if final: break
    # leva a última linha B (e sua coluna -1) para o início
    var x = 0'u
    let carried = line + uint(n * S)
    while x <= uint(w + 31):
      store(line - 32 + x, load(carried - 32 + x))
      x += 32
