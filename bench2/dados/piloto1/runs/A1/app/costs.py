"""M7: custos e indicadores."""

import sqlite3
from fractions import Fraction
from typing import Any

from .clock import shift_minutes, to_minutes
from .core import Context, get
from .errors import conflict, invalid
from .machines import machine_intervals
from .orders import order_steps
from .validation import moment, url_row


def round_half_up(value: Fraction) -> int:
    return (value + Fraction(1, 2)).__floor__()


def order_cost(conn: sqlite3.Connection, order_id: int, good: int) -> dict[str, int | None]:
    materials = conn.execute(
        "SELECT c.quantity, l.unit_cost FROM consumptions c JOIN lots l ON l.id = c.lot_id"
        " WHERE c.order_id = ?",
        (order_id,),
    )
    material_cost = sum(row["quantity"] * row["unit_cost"] for row in materials)
    work = conn.execute(
        "SELECT s.worked_minutes, m.hourly_rate FROM sessions s"
        " JOIN machines m ON m.id = s.machine_id"
        " WHERE s.order_id = ? AND s.status = 'finished'",
        (order_id,),
    )
    cent_minutes = sum(row["worked_minutes"] * row["hourly_rate"] for row in work)
    machine_cost = round_half_up(Fraction(cent_minutes, 60))
    total_cost = material_cost + machine_cost
    return {
        "material_cost": material_cost,
        "machine_cost": machine_cost,
        "total_cost": total_cost,
        "unit_cost": round_half_up(Fraction(total_cost, good)) if good else None,
    }


@get("/api/orders/{id}/cost")
def get_cost(ctx: Context) -> Any:
    order = url_row(ctx.conn, "orders", ctx.path["id"])
    if order["status"] != "done":
        raise conflict("INVALID_STATE")
    return order_cost(ctx.conn, order["id"], order_steps(ctx.conn, order)[-1].good)


def _ratio(numerator: int, denominator: int) -> Fraction | None:
    return Fraction(numerator, denominator) if denominator else None


def _four_places(value: Fraction | None) -> float | None:
    return None if value is None else round_half_up(value * 10_000) / 10_000


@get("/api/machines/{id}/kpis")
def get_kpis(ctx: Context) -> Any:
    machine = url_row(ctx.conn, "machines", ctx.path["id"])
    start_text, end_text = moment(ctx.query, "from"), moment(ctx.query, "to")
    if start_text >= end_text:
        raise invalid()
    start, end = to_minutes(start_text), to_minutes(end_text)

    worked = rework = 0
    intervals = ctx.conn.execute(
        "SELECT s.rework, MIN(w.end, ?) - MAX(w.start, ?) AS minutes"
        " FROM sessions s JOIN work_intervals w ON w.session_id = s.id"
        " WHERE s.machine_id = ? AND s.status = 'finished' AND w.start < ? AND w.end > ?",
        (end, start, machine["id"], end, start),
    )
    for row in intervals:
        worked += row["minutes"]
        rework += row["minutes"] if row["rework"] else 0

    good = scrap = standard = 0
    finished = ctx.conn.execute(
        "SELECT s.good, s.scrap, r.minutes_per_unit FROM sessions s"
        " JOIN orders o ON o.id = s.order_id"
        " JOIN routing_steps r ON r.product_id = o.product_id"
        "  AND r.version = o.routing_version AND r.seq = s.seq"
        " WHERE s.machine_id = ? AND s.status = 'finished'"
        "  AND s.finished_at >= ? AND s.finished_at < ?",
        (machine["id"], start_text, end_text),
    )
    for row in finished:
        good += row["good"]
        scrap += row["scrap"]
        standard += (row["good"] + row["scrap"]) * row["minutes_per_unit"]

    planned = shift_minutes(machine_intervals(machine), start, end)
    availability = _ratio(worked, planned)
    performance = _ratio(standard, worked - rework)
    quality = _ratio(good, good + scrap)
    oee = None
    if availability is not None and performance is not None and quality is not None:
        oee = availability * performance * quality
    return {
        "planned_minutes": planned,
        "worked_minutes": worked,
        "rework_minutes": rework,
        "good": good,
        "scrap": scrap,
        "availability": _four_places(availability),
        "performance": _four_places(performance),
        "quality": _four_places(quality),
        "oee": _four_places(oee),
    }
