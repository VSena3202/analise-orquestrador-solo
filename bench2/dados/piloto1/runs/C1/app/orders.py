"""M3: máquinas e ordens de produção."""

import json
import sqlite3
from dataclasses import dataclass
from typing import Any

from app.errors import conflict, invalid, not_found
from app.http import Req, Router
from app.products import bom_items, latest_version, product_in_body
from app.stock import fifo_lots
from app.timeutil import Interval, parse_clock, weekly_intervals
from app.validation import as_datetime, as_int, as_list, as_object, as_text

router = Router()

STATUSES = ("draft", "released", "in_progress", "done", "cancelled")


def _shift_tuple(shift: dict[str, Any]) -> tuple[int, int, int]:
    start, end = parse_clock(shift["start"]), parse_clock(shift["end"])
    if start is None or end is None:
        raise invalid()
    return shift["weekday"], start, end


def machine_calendar(machine: sqlite3.Row) -> list[Interval]:
    shifts = json.loads(machine["shifts"])
    return weekly_intervals(_shift_tuple(shift) for shift in shifts) or []


@router.post("/api/machines")
def create_machine(req: Req) -> Any:
    body = req.body
    name = as_text(body.get("name"))
    hourly_rate = as_int(body.get("hourly_rate"), 0)
    shifts: list[dict[str, Any]] = []
    for value in as_list(body.get("shifts"), allow_empty=True):
        shift = as_object(value)
        shifts.append(
            {
                "weekday": as_int(shift.get("weekday"), 0, 6),
                "start": as_text(shift.get("start")),
                "end": as_text(shift.get("end")),
            }
        )
        if (shifts[-1]["start"], shifts[-1]["end"]) != (shift["start"], shift["end"]):
            raise invalid()
    if weekly_intervals([_shift_tuple(shift) for shift in shifts]) is None:
        raise invalid()
    machine_id = req.db.execute(
        "INSERT INTO machines (name, hourly_rate, shifts) VALUES (?, ?, ?)",
        (name, hourly_rate, json.dumps(shifts)),
    ).lastrowid
    return {"id": machine_id, "name": name, "hourly_rate": hourly_rate, "shifts": shifts}


@dataclass(frozen=True)
class Step:
    """Etapa congelada na ordem com o seu progresso atual."""

    seq: int
    machine_id: int
    setup_minutes: int
    minutes_per_unit: int
    good: int
    scrap: int
    status: str
    has_open: bool
    target: int  # peças que a etapa anterior entrega; na primeira, a ordem inteira

    @property
    def processed(self) -> int:
        return self.good + self.scrap

    @property
    def remaining(self) -> int:
        return self.target - self.processed


def order_steps(db: sqlite3.Connection, order: sqlite3.Row) -> list[Step]:
    rows = db.execute(
        "SELECT r.seq, r.machine_id, r.setup_minutes, r.minutes_per_unit,"
        " COALESCE(SUM(CASE WHEN s.status = 'finished' THEN s.good END), 0) AS good,"
        " COALESCE(SUM(CASE WHEN s.status = 'finished' THEN s.scrap END), 0) AS scrap,"
        " COALESCE(SUM(s.status = 'finished'), 0) AS finished,"
        " COALESCE(SUM(s.status IN ('running', 'paused')), 0) AS open"
        " FROM routing_steps r LEFT JOIN sessions s ON s.order_id = ? AND s.seq = r.seq"
        " WHERE r.product_id = ? AND r.version = ? GROUP BY r.seq ORDER BY r.seq",
        (order["id"], order["product_id"], order["routing_version"]),
    )
    steps: list[Step] = []
    target, previous_done = order["quantity"], True
    for row in rows:
        previous_done = previous_done and row["good"] + row["scrap"] == target
        if previous_done:
            status = "done"
        else:
            status = "in_progress" if row["finished"] or row["open"] else "pending"
        steps.append(
            Step(
                seq=row["seq"],
                machine_id=row["machine_id"],
                setup_minutes=row["setup_minutes"],
                minutes_per_unit=row["minutes_per_unit"],
                good=row["good"],
                scrap=row["scrap"],
                status=status,
                has_open=bool(row["open"]),
                target=target,
            )
        )
        target = row["good"]
    return steps


def find_order(db: sqlite3.Connection, order_id: int) -> sqlite3.Row | None:
    row: sqlite3.Row | None = db.execute(
        "SELECT * FROM orders WHERE id = ?", (order_id,)
    ).fetchone()
    return row


def order_in_url(req: Req) -> sqlite3.Row:
    order = find_order(req.db, req.path_int("id"))
    if order is None:
        raise not_found()
    return order


def get_existing_order(db: sqlite3.Connection, order_id: int) -> sqlite3.Row:
    order = find_order(db, order_id)
    assert order is not None
    return order


def set_status(db: sqlite3.Connection, order_id: int, status: str) -> None:
    db.execute("UPDATE orders SET status = ? WHERE id = ?", (status, order_id))


def order_view(db: sqlite3.Connection, order: sqlite3.Row) -> dict[str, Any]:
    steps = order_steps(db, order)
    reservations = db.execute(
        "SELECT m.lot_id, l.product_id, m.quantity FROM order_materials m"
        " JOIN lots l ON l.id = m.lot_id WHERE m.order_id = ? AND m.consumed = 0"
        " ORDER BY l.product_id, l.at, l.id",
        (order["id"],),
    )
    fields = (
        "id", "product_id", "quantity", "due", "priority", "status", "bom_version",
        "routing_version",
    )  # fmt: skip
    return {
        **{field: order[field] for field in fields},
        "good": steps[-1].good,
        "scrap": sum(step.scrap for step in steps),
        "steps": [
            {
                "seq": step.seq,
                "machine_id": step.machine_id,
                "setup_minutes": step.setup_minutes,
                "minutes_per_unit": step.minutes_per_unit,
                "good": step.good,
                "scrap": step.scrap,
                "status": step.status,
            }
            for step in steps
        ],
        "reservations": [dict(row) for row in reservations],
    }


def _current_view(db: sqlite3.Connection, order_id: int) -> dict[str, Any]:
    return order_view(db, get_existing_order(db, order_id))


@router.post("/api/orders")
def create_order(req: Req) -> Any:
    db, body = req.db, req.body
    product = product_in_body(db, body.get("product_id"))
    if product["type"] != "made":
        raise invalid()
    quantity = as_int(body.get("quantity"))
    due = as_datetime(body.get("due"))
    priority = as_int(body.get("priority"), 1, 5)
    bom_version = latest_version(db, "bom_items", product["id"])
    if not bom_version:
        raise conflict("BOM_MISSING")
    routing_version = latest_version(db, "routing_steps", product["id"])
    if not routing_version:
        raise conflict("ROUTING_MISSING")
    order_id = db.execute(
        "INSERT INTO orders (product_id, quantity, due, priority, status, bom_version,"
        " routing_version) VALUES (?, ?, ?, ?, 'draft', ?, ?)",
        (product["id"], quantity, due, priority, bom_version, routing_version),
    ).lastrowid
    assert order_id is not None
    return _current_view(db, order_id)


@router.get("/api/orders")
def list_orders(req: Req) -> Any:
    orders = req.db.execute("SELECT * FROM orders ORDER BY id").fetchall()
    return [order_view(req.db, order) for order in orders]


@router.get("/api/orders/{id}")
def get_order(req: Req) -> Any:
    return order_view(req.db, order_in_url(req))


@router.post("/api/orders/{id}/release", 200)
def release(req: Req) -> Any:
    db, order = req.db, order_in_url(req)
    if order["status"] != "draft":
        raise conflict("INVALID_STATE")
    for item in bom_items(db, order["product_id"], order["bom_version"]):
        missing = item["quantity"] * order["quantity"]
        for lot in fifo_lots(db, item["component_id"]):
            taken = min(missing, lot["on_hand"] - lot["reserved"])
            if lot["blocked"] or taken == 0:
                continue
            db.execute("UPDATE lots SET reserved = reserved + ? WHERE id = ?", (taken, lot["id"]))
            db.execute(
                "INSERT INTO order_materials (order_id, lot_id, quantity) VALUES (?, ?, ?)",
                (order["id"], lot["id"], taken),
            )
            missing -= taken
        if missing:
            raise conflict("INSUFFICIENT_STOCK")  # a transação desfaz as reservas parciais
    set_status(db, order["id"], "released")
    return _current_view(db, order["id"])


@router.post("/api/orders/{id}/cancel", 200)
def cancel(req: Req) -> Any:
    db, order = req.db, order_in_url(req)
    if order["status"] not in ("draft", "released"):
        raise conflict("INVALID_STATE")
    db.execute(
        "UPDATE lots SET reserved = reserved - m.quantity FROM order_materials m"
        " WHERE m.lot_id = lots.id AND m.order_id = ?",
        (order["id"],),
    )
    db.execute("DELETE FROM order_materials WHERE order_id = ?", (order["id"],))
    set_status(db, order["id"], "cancelled")
    return _current_view(db, order["id"])


def consume_reservations(db: sqlite3.Connection, order_id: int) -> None:
    db.execute(
        "UPDATE lots SET on_hand = on_hand - m.quantity, reserved = reserved - m.quantity"
        " FROM order_materials m WHERE m.lot_id = lots.id AND m.order_id = ?",
        (order_id,),
    )
    db.execute("UPDATE order_materials SET consumed = 1 WHERE order_id = ?", (order_id,))
