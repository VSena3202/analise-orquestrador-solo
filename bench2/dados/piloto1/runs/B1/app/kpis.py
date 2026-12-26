"""Indicadores de máquina."""

from fractions import Fraction
from typing import Any

from app import machines
from app.core import validation
from app.core.errors import invalid, not_found
from app.core.money import round_half_up
from app.core.timeutil import to_minutes
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_WEEK = 7 * 24 * 60


def _shift_minutes_before(intervals: list[tuple[int, int]], moment: int) -> int:
    """Minutos de turno entre a origem (uma segunda-feira) e moment."""
    weeks, rest = divmod(moment, _WEEK)
    full_week = sum(end - start for start, end in intervals)
    return weeks * full_week + sum(max(0, min(end, rest) - start) for start, end in intervals)


def _ratio(numerator: int, denominator: int) -> Fraction | None:
    return Fraction(numerator, denominator) if denominator else None


def _rounded(value: Fraction | None) -> float | None:
    if value is None:
        return None
    return round_half_up(value.numerator * 10000, value.denominator) / 10000


@api.get("/api/machines/{id}/kpis")
def get_kpis(ctx: Ctx) -> dict[str, Any]:
    machine_id = ctx.path_id("id")
    if ctx.conn.execute("SELECT 1 FROM machines WHERE id = ?", (machine_id,)).fetchone() is None:
        raise not_found()
    since = validation.parse_datetime_text(ctx.query.get("from"))
    until = validation.parse_datetime_text(ctx.query.get("to"))
    if since >= until:
        raise invalid()
    first, last = to_minutes(since), to_minutes(until)

    intervals = machines.weekly_intervals(ctx.conn, machine_id)
    planned = _shift_minutes_before(intervals, last) - _shift_minutes_before(intervals, first)

    worked = rework = 0
    for row in ctx.conn.execute(
        'SELECT s.rework, g.start, g."end" FROM sessions s'
        " JOIN session_segments g ON g.session_id = s.id"
        " WHERE s.machine_id = ? AND s.status = 'finished'"
        ' AND g.start < ? AND g."end" > ?',
        (machine_id, until, since),
    ):
        minutes = min(to_minutes(row["end"]), last) - max(to_minutes(row["start"]), first)
        worked += minutes
        if row["rework"]:
            rework += minutes

    good = scrap = standard = 0
    for row in ctx.conn.execute(
        "SELECT s.good, s.scrap, r.minutes_per_unit FROM sessions s"
        " JOIN orders o ON o.id = s.order_id"
        " JOIN routing_steps r ON r.product_id = o.product_id"
        " AND r.version = o.routing_version AND r.seq = s.seq"
        " WHERE s.machine_id = ? AND s.status = 'finished'"
        " AND s.finished_at >= ? AND s.finished_at < ?",
        (machine_id, since, until),
    ):
        good += row["good"]
        scrap += row["scrap"]
        standard += (row["good"] + row["scrap"]) * row["minutes_per_unit"]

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
        "availability": _rounded(availability),
        "performance": _rounded(performance),
        "quality": _rounded(quality),
        "oee": _rounded(oee),
    }
