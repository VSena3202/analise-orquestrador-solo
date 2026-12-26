"""M3: ordens de produção, reserva e cancelamento."""

import sqlite3
from dataclasses import dataclass
from typing import Any

from .core import Context, get, post
from .errors import conflict, invalid
from .products import bom_items, latest_version
from .stock import fifo_lots, set_balance
from .validation import body_row, fetch, integer, moment, url_row

ORDER_STATUSES = ("draft", "released", "in_progress", "done", "cancelled")


@dataclass
class Step:
    """Etapa de uma ordem, com os totais das sessões finished."""

    seq: int
    machine_id: int
    setup_minutes: int
    minutes_per_unit: int
    good: int
    scrap: int
    incoming: int  # peças que chegam: quantidade da ordem ou good anterior
    has_open: bool
    status: str

    @property
    def processed(self) -> int:
        return self.good + self.scrap

    @property
    def remaining(self) -> int:
        return self.incoming - self.processed

    def view(self) -> dict[str, Any]:
        return {
            "seq": self.seq,
            "machine_id": self.machine_id,
            "setup_minutes": self.setup_minutes,
            "minutes_per_unit": self.minutes_per_unit,
            "good": self.good,
            "scrap": self.scrap,
            "status": self.status,
        }


def order_steps(conn: sqlite3.Connection, order: sqlite3.Row) -> list[Step]:
    rows = conn.execute(
        """
        SELECT r.seq, r.machine_id, r.setup_minutes, r.minutes_per_unit,
               COALESCE(SUM(CASE WHEN s.status = 'finished' THEN s.good END), 0) AS good,
               COALESCE(SUM(CASE WHEN s.status = 'finished' THEN s.scrap END), 0) AS scrap,
               COALESCE(SUM(s.status = 'finished'), 0) AS finished,
               COALESCE(SUM(s.status IN ('running', 'paused')), 0) AS open
        FROM routing_steps r
        LEFT JOIN sessions s ON s.order_id = ? AND s.seq = r.seq
        WHERE r.product_id = ? AND r.version = ?
        GROUP BY r.seq ORDER BY r.seq
        """,
        (order["id"], order["product_id"], order["routing_version"]),
    )
    steps: list[Step] = []
    incoming, previous_done = order["quantity"], True
    for row in rows:
        done = previous_done and row["good"] + row["scrap"] == incoming
        if done:
            status = "done"
        else:
            status = "in_progress" if row["open"] or row["finished"] else "pending"
        steps.append(
            Step(
                seq=row["seq"],
                machine_id=row["machine_id"],
                setup_minutes=row["setup_minutes"],
                minutes_per_unit=row["minutes_per_unit"],
                good=row["good"],
                scrap=row["scrap"],
                incoming=incoming,
                has_open=bool(row["open"]),
                status=status,
            )
        )
        incoming, previous_done = row["good"], done
    return steps


def order_reservations(conn: sqlite3.Connection, order_id: int) -> list[sqlite3.Row]:
    return conn.execute(
        "SELECT r.lot_id, l.product_id, r.quantity, l.on_hand, l.reserved"
        " FROM reservations r JOIN lots l ON l.id = r.lot_id"
        " WHERE r.order_id = ? ORDER BY l.product_id, l.at, l.id",
        (order_id,),
    ).fetchall()


def order_view(conn: sqlite3.Connection, order: sqlite3.Row) -> dict[str, Any]:
    steps = order_steps(conn, order)
    return {
        "id": order["id"],
        "product_id": order["product_id"],
        "quantity": order["quantity"],
        "due": order["due"],
        "priority": order["priority"],
        "status": order["status"],
        "bom_version": order["bom_version"],
        "routing_version": order["routing_version"],
        "good": steps[-1].good,
        "scrap": sum(step.scrap for step in steps),
        "steps": [step.view() for step in steps],
        "reservations": [
            {field: row[field] for field in ("lot_id", "product_id", "quantity")}
            for row in order_reservations(conn, order["id"])
        ],
    }


def current_order(conn: sqlite3.Connection, order_id: int) -> dict[str, Any]:
    row = fetch(conn, "orders", order_id)
    assert row is not None
    return order_view(conn, row)


def set_order_status(conn: sqlite3.Connection, order_id: int, status: str) -> None:
    conn.execute("UPDATE orders SET status = ? WHERE id = ?", (status, order_id))


@post("/api/orders")
def create_order(ctx: Context) -> Any:
    data = ctx.json()
    product = body_row(ctx.conn, "products", data, "product_id")
    quantity = integer(data, "quantity", 1)
    due = moment(data, "due")
    priority = integer(data, "priority", 1, 5)
    if product["type"] != "made":
        raise invalid()
    bom_version = latest_version(ctx.conn, "bom_items", product["id"])
    if not bom_version:
        raise conflict("BOM_MISSING")
    routing_version = latest_version(ctx.conn, "routing_steps", product["id"])
    if not routing_version:
        raise conflict("ROUTING_MISSING")
    order_id = ctx.conn.execute(
        "INSERT INTO orders"
        " (product_id, quantity, due, priority, status, bom_version, routing_version)"
        " VALUES (?, ?, ?, ?, 'draft', ?, ?)",
        (product["id"], quantity, due, priority, bom_version, routing_version),
    ).lastrowid
    assert order_id is not None
    return current_order(ctx.conn, order_id)


@get("/api/orders")
def list_orders(ctx: Context) -> Any:
    rows = ctx.conn.execute("SELECT * FROM orders ORDER BY id").fetchall()
    return [order_view(ctx.conn, row) for row in rows]


@get("/api/orders/{id}")
def get_order(ctx: Context) -> Any:
    return order_view(ctx.conn, url_row(ctx.conn, "orders", ctx.path["id"]))


@post("/api/orders/{id}/release", 200)
def release(ctx: Context) -> Any:
    conn = ctx.conn
    order = url_row(conn, "orders", ctx.path["id"])
    if order["status"] != "draft":
        raise conflict("INVALID_STATE")
    for item in bom_items(conn, order["product_id"], order["bom_version"]):
        missing = item["quantity"] * order["quantity"]
        for lot in fifo_lots(conn, item["component_id"]):
            taken = min(missing, lot["on_hand"] - lot["reserved"])
            if lot["blocked"] or taken == 0:
                continue
            set_balance(conn, lot["id"], lot["on_hand"], lot["reserved"] + taken)
            conn.execute(
                "INSERT INTO reservations VALUES (?, ?, ?)", (order["id"], lot["id"], taken)
            )
            missing -= taken
        if missing:
            raise conflict("INSUFFICIENT_STOCK")  # a transação desfaz as reservas parciais
    set_order_status(conn, order["id"], "released")
    return current_order(conn, order["id"])


@post("/api/orders/{id}/cancel", 200)
def cancel(ctx: Context) -> Any:
    conn = ctx.conn
    order = url_row(conn, "orders", ctx.path["id"])
    if order["status"] not in ("draft", "released"):
        raise conflict("INVALID_STATE")
    for row in order_reservations(conn, order["id"]):
        set_balance(conn, row["lot_id"], row["on_hand"], row["reserved"] - row["quantity"])
    conn.execute("DELETE FROM reservations WHERE order_id = ?", (order["id"],))
    set_order_status(conn, order["id"], "cancelled")
    return current_order(conn, order["id"])


def consume_reservations(conn: sqlite3.Connection, order_id: int) -> None:
    for row in order_reservations(conn, order_id):
        quantity = row["quantity"]
        set_balance(conn, row["lot_id"], row["on_hand"] - quantity, row["reserved"] - quantity)
        conn.execute(
            "INSERT INTO consumptions VALUES (?, ?, ?)", (order_id, row["lot_id"], quantity)
        )
    conn.execute("DELETE FROM reservations WHERE order_id = ?", (order_id,))
