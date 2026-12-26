"""M3: máquinas e roteiros."""

import json
import sqlite3
from typing import Any

from .clock import Interval, week_intervals
from .core import Context, post
from .errors import invalid
from .products import latest_version
from .validation import as_object, body_row, integer, items, text, time_of_day, url_row


def machine_intervals(machine: sqlite3.Row) -> list[Interval]:
    return week_intervals(json.loads(machine["shifts"]))


@post("/api/machines")
def create_machine(ctx: Context) -> Any:
    data = ctx.json()
    name = text(data, "name")
    hourly_rate = integer(data, "hourly_rate", 0)
    shifts = [
        {
            "weekday": integer(shift, "weekday", 0, 6),
            "start": time_of_day(shift, "start"),
            "end": time_of_day(shift, "end"),
        }
        for shift in map(as_object, items(data, "shifts"))
    ]
    week_intervals(shifts)
    machine_id = ctx.conn.execute(
        "INSERT INTO machines (name, hourly_rate, shifts) VALUES (?, ?, ?)",
        (name, hourly_rate, json.dumps(shifts)),
    ).lastrowid
    return {"id": machine_id, "name": name, "hourly_rate": hourly_rate, "shifts": shifts}


@post("/api/products/{id}/routing")
def create_routing(ctx: Context) -> Any:
    product = url_row(ctx.conn, "products", ctx.path["id"])
    entries = [as_object(step) for step in items(ctx.json(), "steps", 1)]
    if product["type"] != "made":
        raise invalid()
    steps = [
        {
            "seq": seq,
            "machine_id": body_row(ctx.conn, "machines", step, "machine_id")["id"],
            "setup_minutes": integer(step, "setup_minutes", 0),
            "minutes_per_unit": integer(step, "minutes_per_unit", 1),
        }
        for seq, step in enumerate(entries, 1)
    ]
    version = latest_version(ctx.conn, "routing_steps", product["id"]) + 1
    ctx.conn.executemany(
        "INSERT INTO routing_steps VALUES (?, ?, ?, ?, ?, ?)",
        [(product["id"], version, *step.values()) for step in steps],
    )
    return {"version": version, "steps": steps}
