"""Máquinas, turnos e roteiro."""

import sqlite3
from itertools import pairwise
from typing import Any

from app import products
from app.core.errors import invalid
from app.core.validation import get_int, get_list, get_text, get_time
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_DAY = 24 * 60
_WEEK = 7 * _DAY


def _clock_minutes(text: str) -> int:
    hours, minutes = text.split(":")
    return int(hours) * 60 + int(minutes)


def _week_pieces(weekday: int, start: str, end: str) -> list[tuple[int, int]]:
    """Trechos [início, fim) do turno em 0..10080, divididos na virada de domingo."""
    first = weekday * _DAY + _clock_minutes(start)
    last = weekday * _DAY + _clock_minutes(end)
    if last <= first:
        last += _DAY
    if last <= _WEEK:
        return [(first, last)]
    return [(first, _WEEK), (0, last - _WEEK)]


def weekly_intervals(conn: sqlite3.Connection, machine_id: int) -> list[tuple[int, int]]:
    """Turnos da máquina em minutos da semana, ordenados e com os encostados fundidos."""
    rows = conn.execute(
        'SELECT weekday, start, "end" FROM machine_shifts WHERE machine_id = ?', (machine_id,)
    )
    pieces = sorted(
        piece for row in rows for piece in _week_pieces(row["weekday"], row["start"], row["end"])
    )
    merged: list[tuple[int, int]] = []
    for start, end in pieces:
        if merged and start <= merged[-1][1]:
            merged[-1] = (merged[-1][0], max(merged[-1][1], end))
        else:
            merged.append((start, end))
    return merged


def _parse_shifts(body: dict[str, Any]) -> list[tuple[int, str, str]]:
    shifts = []
    pieces: list[tuple[int, int]] = []
    for item in get_list(body, "shifts"):
        weekday = get_int(item, "weekday", minimum=0, maximum=6)
        start = get_time(item, "start")
        end = get_time(item, "end")
        if start == end:
            raise invalid()
        shifts.append((weekday, start, end))
        pieces.extend(_week_pieces(weekday, start, end))
    pieces.sort()
    if any(start < previous_end for (_, previous_end), (start, _) in pairwise(pieces)):
        raise invalid()
    return shifts


@api.post("/api/machines", status=201)
def create_machine(ctx: Ctx) -> dict[str, Any]:
    body = ctx.body()
    name = get_text(body, "name")
    hourly_rate = get_int(body, "hourly_rate", minimum=0)
    shifts = _parse_shifts(body)
    machine_id = ctx.conn.execute(
        "INSERT INTO machines (name, hourly_rate) VALUES (?, ?)", (name, hourly_rate)
    ).lastrowid
    ctx.conn.executemany(
        "INSERT INTO machine_shifts VALUES (?, ?, ?, ?, ?)",
        [(machine_id, position, *shift) for position, shift in enumerate(shifts)],
    )
    return {
        "id": machine_id,
        "name": name,
        "hourly_rate": hourly_rate,
        "shifts": [{"weekday": day, "start": start, "end": end} for day, start, end in shifts],
    }


@api.post("/api/products/{id}/routing", status=201)
def create_routing(ctx: Ctx) -> dict[str, Any]:
    product = products.get_product(ctx.conn, ctx.path_id("id"))
    items = get_list(ctx.body(), "steps", min_items=1)
    if product["type"] != "made":
        raise invalid()
    steps = []
    for seq, item in enumerate(items, start=1):
        step = {
            "seq": seq,
            "machine_id": get_int(item, "machine_id"),
            "setup_minutes": get_int(item, "setup_minutes", minimum=0),
            "minutes_per_unit": get_int(item, "minutes_per_unit", minimum=1),
        }
        found = ctx.conn.execute("SELECT 1 FROM machines WHERE id = ?", (step["machine_id"],))
        if found.fetchone() is None:
            raise invalid()
        steps.append(step)
    version = ctx.conn.execute(
        "SELECT COALESCE(MAX(version), 0) + 1 FROM routing_versions WHERE product_id = ?",
        (product["id"],),
    ).fetchone()[0]
    ctx.conn.execute("INSERT INTO routing_versions VALUES (?, ?)", (product["id"], version))
    ctx.conn.executemany(
        "INSERT INTO routing_steps VALUES (?, ?, ?, ?, ?, ?)",
        [(product["id"], version, *step.values()) for step in steps],
    )
    return {"version": version, "steps": steps}
