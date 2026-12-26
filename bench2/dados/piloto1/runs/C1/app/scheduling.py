"""M5: simulação de sequenciamento com capacidade finita."""

from typing import Any

from app.errors import conflict, invalid
from app.http import Req, Router
from app.orders import find_order, machine_calendar, order_steps
from app.timeutil import Interval, allocate, format_minutes, to_minutes
from app.validation import as_datetime, as_int, as_list

router = Router()


def _span(segment: Interval) -> dict[str, str]:
    return {"start": format_minutes(segment[0]), "end": format_minutes(segment[1])}


@router.post("/api/schedule", 200)
def schedule(req: Req) -> Any:
    db, body = req.db, req.body
    origin = to_minutes(as_datetime(body.get("from")))
    order_ids = [as_int(value) for value in as_list(body.get("order_ids"))]
    if len(set(order_ids)) != len(order_ids):
        raise invalid()
    orders = []
    for order_id in order_ids:
        order = find_order(db, order_id)
        if order is None:
            raise invalid()
        orders.append(order)
    if any(order["status"] not in ("draft", "released") for order in orders):
        raise conflict("INVALID_STATE")

    calendars = {
        machine["id"]: machine_calendar(machine) for machine in db.execute("SELECT * FROM machines")
    }
    machine_free: dict[int, int] = {}
    operations: list[dict[str, Any]] = []
    late: list[dict[str, int]] = []
    for order in sorted(orders, key=lambda row: (row["priority"], row["due"], row["id"])):
        previous_end = origin
        for step in order_steps(db, order):
            segments = allocate(
                calendars[step.machine_id],
                max(previous_end, machine_free.get(step.machine_id, origin)),
                step.setup_minutes + step.minutes_per_unit * order["quantity"],
            )
            if segments is None:
                raise conflict("NO_CAPACITY")
            previous_end = machine_free[step.machine_id] = segments[-1][1]
            operations.append(
                {
                    "order_id": order["id"],
                    "seq": step.seq,
                    "machine_id": step.machine_id,
                    **_span((segments[0][0], previous_end)),
                    "segments": [_span(segment) for segment in segments],
                }
            )
        delay = previous_end - to_minutes(order["due"])
        if delay > 0:
            late.append({"order_id": order["id"], "minutes_late": delay})
    return {"operations": operations, "late": sorted(late, key=lambda item: item["order_id"])}
