"""M7: custos e indicadores."""

from fractions import Fraction
from typing import Any

from app.costs import divide_half_up, order_cost
from app.errors import conflict, invalid, not_found
from app.http import Req, Router
from app.orders import machine_calendar, order_in_url, order_steps
from app.timeutil import planned_minutes, to_minutes
from app.validation import as_datetime

router = Router()


@router.get("/api/orders/{id}/cost")
def get_cost(req: Req) -> Any:
    order = order_in_url(req)
    if order["status"] != "done":
        raise conflict("INVALID_STATE")
    return order_cost(req.db, order["id"], order_steps(req.db, order)[-1].good)


def _ratio(numerator: int, denominator: int) -> Fraction | None:
    return Fraction(numerator, denominator) if denominator else None


def _rounded(value: Fraction | None) -> float | None:
    if value is None:
        return None
    return divide_half_up(value.numerator * 10_000, value.denominator) / 10_000


@router.get("/api/machines/{id}/kpis")
def get_kpis(req: Req) -> Any:
    db = req.db
    machine = db.execute(
        "SELECT * FROM machines WHERE id = ?", (req.path_int("id"),)
    ).fetchone()
    if machine is None:
        raise not_found()
    start = as_datetime(req.query.get("from"))
    end = as_datetime(req.query.get("to"))
    if start >= end:
        raise invalid()
    low, high = to_minutes(start), to_minutes(end)

    worked = rework = 0
    periods = db.execute(
        "SELECT s.rework, w.start_at, w.end_at FROM sessions s"
        " JOIN work_periods w ON w.session_id = s.id WHERE s.machine_id = ?"
        " AND s.status = 'finished' AND w.start_at < ? AND w.end_at > ?",
        (machine["id"], end, start),
    )
    for period in periods:
        inside = min(high, to_minutes(period["end_at"])) - max(low, to_minutes(period["start_at"]))
        worked += inside
        rework += inside if period["rework"] else 0

    good = scrap = ideal = 0
    finished = db.execute(
        "SELECT s.good, s.scrap, r.minutes_per_unit FROM sessions s"
        " JOIN orders o ON o.id = s.order_id JOIN routing_steps r"
        " ON r.product_id = o.product_id AND r.version = o.routing_version AND r.seq = s.seq"
        " WHERE s.machine_id = ? AND s.status = 'finished'"
        " AND s.finished_at >= ? AND s.finished_at < ?",
        (machine["id"], start, end),
    )
    for row in finished:
        good += row["good"]
        scrap += row["scrap"]
        ideal += (row["good"] + row["scrap"]) * row["minutes_per_unit"]

    planned = planned_minutes(machine_calendar(machine), low, high)
    availability = _ratio(worked, planned)
    performance = _ratio(ideal, worked - rework)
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
        "availability": _rounded(availability),
        "performance": _rounded(performance),
        "quality": _rounded(quality),
        "oee": _rounded(oee),
    }
