"""Custo da ordem, em centavos inteiros."""

import sqlite3
from typing import Any


def divide_half_up(numerator: int, denominator: int) -> int:
    """Divisão de não negativos com arredondamento de metade para cima."""
    return (2 * numerator + denominator) // (2 * denominator)


def order_cost(db: sqlite3.Connection, order_id: int, good: int) -> dict[str, Any]:
    materials = db.execute(
        "SELECT m.quantity, l.unit_cost FROM order_materials m JOIN lots l ON l.id = m.lot_id"
        " WHERE m.order_id = ? AND m.consumed = 1",
        (order_id,),
    )
    material_cost = sum(row["quantity"] * int(row["unit_cost"]) for row in materials)
    work = db.execute(
        "SELECT s.worked_minutes, m.hourly_rate FROM sessions s"
        " JOIN machines m ON m.id = s.machine_id WHERE s.order_id = ? AND s.status = 'finished'",
        (order_id,),
    )
    machine_cost = divide_half_up(
        sum(row["worked_minutes"] * row["hourly_rate"] for row in work), 60
    )
    total = material_cost + machine_cost
    return {
        "material_cost": material_cost,
        "machine_cost": machine_cost,
        "total_cost": total,
        "unit_cost": divide_half_up(total, good) if good else None,
    }
