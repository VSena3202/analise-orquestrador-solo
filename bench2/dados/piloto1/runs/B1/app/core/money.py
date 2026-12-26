"""Aritmética exata de dinheiro."""


def round_half_up(numerator: int, denominator: int) -> int:
    """Arredonda numerator/denominator (não negativo), metade para cima."""
    return (2 * numerator + denominator) // (2 * denominator)
