## Processador de lotes binários para câmera monocromática (stdin -> stdout).
import src/[bufio, reconstrucao, suavizacao, contorno, contraste, distancia]

# Ligação estática: evita mapear o carregador dinâmico, libc.so e libm.so.
{.passL: "-static".}

proc main() =
  while true:
    let c = lerCabecalho()
    if c == 0: break
    let
      op = byteAt(c, 0)
      r = byteAt(c, 1)
      w = byteAt(c, 2) or (byteAt(c, 3) shl 8)
      h = byteAt(c, 4) or (byteAt(c, 5) shl 8)
    case op
    of 1: reconstruir(w, h)
    of 2: suavizar(w, h, r)
    of 3: contornar(w, h)
    of 4: contrastar(w, h, r)
    of 5: distanciar(w, h)
    else: quit(1)
  descarregar()

main()
