"""M5: simulação de sequenciamento com capacidade finita."""

from typing import Any

from .clock import Interval, allocate, to_minutes, to_text
from .core import Context, post
from .errors import conflict, invalid
from .machines import machine_intervals
from .orders import order_steps
from .validation import body_row, items, moment


def _span(interval: Interval) -> dict[str, str]:
    return {"start": to_text(interval[0]), "end": to_text(interval[1])}


@post("/api/schedule", 200)
def schedule(ctx: Context) -> Any:
    data = ctx.json()
    begin = to_minutes(moment(data, "from"))
    orders = [
        body_row(ctx.conn, "orders", {"id": order_id}, "id")
        for order_id in items(data, "order_ids", 1)
    ]
    if len({order["id"] for order in orders}) != len(orders):
        raise invalid()
    if any(order["status"] not in ("draft", "released") for order in orders):
        raise conflict("INVALID_STATE")

    orders.sort(key=lambda order: (order["priority"], order["due"], order["id"]))
    plan = [(order, order_steps(ctx.conn, order)) for order in orders]
    machines = ctx.conn.execute("SELECT * FROM machines")
    shifts = {machine["id"]: machine_intervals(machine) for machine in machines}
    if any(not shifts[step.machine_id] for _, steps in plan for step in steps):
        raise conflict("NO_CAPACITY")

    operations: list[dict[str, Any]] = []
    late: list[dict[str, int]] = []
    machine_free: dict[int, int] = {}
    for order, steps in plan:
        ready = begin
        for step in steps:
            segments = allocate(
                shifts[step.machine_id],
                max(ready, machine_free.get(step.machine_id, begin)),
                step.setup_minutes + step.minutes_per_unit * order["quantity"],
            )
            ready = machine_free[step.machine_id] = segments[-1][1]
            operations.append(
                {
                    "order_id": order["id"],
                    "seq": step.seq,
                    "machine_id": step.machine_id,
                    **_span((segments[0][0], ready)),
                    "segments": [_span(segment) for segment in segments],
                }
            )
        delay = ready - to_minutes(order["due"])
        if delay > 0:
            late.append({"order_id": order["id"], "minutes_late": delay})
    late.sort(key=lambda entry: entry["order_id"])
    return {"operations": operations, "late": late}
