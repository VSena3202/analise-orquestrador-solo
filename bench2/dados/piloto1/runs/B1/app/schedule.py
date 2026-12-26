"""Sequenciamento."""

import sqlite3
from typing import Any

from app import machines, orders
from app.core import validation
from app.core.errors import conflict, invalid
from app.core.timeutil import from_minutes, to_minutes
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_WEEK = 7 * 24 * 60
_LAST_MINUTE = to_minutes("9999-12-31T23:59")


def _allocate(
    intervals: list[tuple[int, int]], earliest: int, duration: int
) -> list[tuple[int, int]]:
    """Segmentos de turno, a partir de earliest, que somam duration (>= 1)."""
    segments: list[tuple[int, int]] = []
    week = earliest - earliest % _WEEK
    while week <= _LAST_MINUTE:  # quantidades absurdas não prendem o laço
        for shift_start, shift_end in intervals:
            start = max(week + shift_start, earliest)
            end = min(week + shift_end, start + duration)
            if start >= end:
                continue
            if segments and segments[-1][1] == start:
                segments[-1] = (segments[-1][0], end)
            else:
                segments.append((start, end))
            duration -= end - start
            if not duration:
                return segments
        week += _WEEK
    raise invalid()


def _read_orders(conn: sqlite3.Connection, order_ids: object) -> list[sqlite3.Row]:
    if (
        not isinstance(order_ids, list)
        or not order_ids
        or not all(type(item) is int for item in order_ids)
        or len(set(order_ids)) != len(order_ids)
    ):
        raise invalid()
    found = []
    for order_id in order_ids:
        row = conn.execute("SELECT * FROM orders WHERE id = ?", (order_id,)).fetchone()
        if row is None:
            raise invalid()
        found.append(row)
    return found


@api.post("/api/schedule")
def make_schedule(ctx: Ctx) -> dict[str, Any]:
    body = ctx.body()
    origin = to_minutes(validation.get_datetime(body, "from"))
    selected = _read_orders(ctx.conn, body.get("order_ids"))
    if any(order["status"] not in ("draft", "released") for order in selected):
        raise conflict("INVALID_STATE")
    selected.sort(key=lambda order: (order["priority"], order["due"], order["id"]))
    steps = {order["id"]: orders.load_steps(ctx.conn, order) for order in selected}
    shifts = {
        step["machine_id"]: machines.weekly_intervals(ctx.conn, step["machine_id"])
        for order_steps in steps.values()
        for step in order_steps
    }
    if not all(shifts.values()):
        raise conflict("NO_CAPACITY")

    operations = []
    late = []
    machine_free: dict[int, int] = {}
    for order in selected:
        end = origin
        for step in steps[order["id"]]:
            machine_id = step["machine_id"]
            segments = _allocate(
                shifts[machine_id],
                max(end, machine_free.get(machine_id, origin)),
                step["setup_minutes"] + step["minutes_per_unit"] * order["quantity"],
            )
            end = machine_free[machine_id] = segments[-1][1]
            operations.append(
                {
                    "order_id": order["id"],
                    "seq": step["seq"],
                    "machine_id": machine_id,
                    "start": from_minutes(segments[0][0]),
                    "end": from_minutes(end),
                    "segments": [
                        {"start": from_minutes(first), "end": from_minutes(last)}
                        for first, last in segments
                    ],
                }
            )
        delay = end - to_minutes(order["due"])
        if delay > 0:
            late.append({"order_id": order["id"], "minutes_late": delay})
    late.sort(key=lambda item: item["order_id"])
    return {"operations": operations, "late": late}
