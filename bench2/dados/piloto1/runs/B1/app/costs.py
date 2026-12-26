"""Custos das ordens."""

import sqlite3

from app import orders
from app.core.errors import conflict
from app.core.money import round_half_up
from app.core.web import ApiRouter, Ctx

api = ApiRouter()


def order_cost(conn: sqlite3.Connection, order_id: int) -> dict[str, int | None]:
    """Custos pelo que foi consumido e apontado; não confere o status da ordem."""
    consumed = conn.execute(
        "SELECT c.quantity, l.unit_cost FROM consumptions c JOIN lots l ON l.id = c.lot_id"
        " WHERE c.order_id = ?",
        (order_id,),
    )
    material = sum(row["quantity"] * row["unit_cost"] for row in consumed)
    worked = conn.execute(
        "SELECT s.worked_minutes, m.hourly_rate FROM sessions s"
        " JOIN machines m ON m.id = s.machine_id"
        " WHERE s.order_id = ? AND s.status = 'finished'",
        (order_id,),
    )
    machine = round_half_up(sum(row["worked_minutes"] * row["hourly_rate"] for row in worked), 60)
    total = material + machine
    steps = orders.load_steps(conn, orders.get_order(conn, order_id))
    good = orders.step_totals(conn, order_id).get(steps[-1]["seq"], (0, 0))[0]
    return {
        "material_cost": material,
        "machine_cost": machine,
        "total_cost": total,
        "unit_cost": round_half_up(total, good) if good else None,
    }


@api.get("/api/orders/{id}/cost")
def get_cost(ctx: Ctx) -> dict[str, int | None]:
    order = orders.get_order(ctx.conn, ctx.path_id("id"))
    if order["status"] != "done":
        raise conflict("INVALID_STATE")
    return order_cost(ctx.conn, order["id"])
