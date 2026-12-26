"""Ordens de produção."""

import sqlite3
from typing import Any

from app import products
from app.core.errors import conflict, invalid, not_found
from app.core.validation import get_datetime, get_int
from app.core.web import ApiRouter, Ctx

api = ApiRouter()


def get_order(conn: sqlite3.Connection, order_id: int) -> sqlite3.Row:
    row: sqlite3.Row | None = conn.execute(
        "SELECT * FROM orders WHERE id = ?", (order_id,)
    ).fetchone()
    if row is None:
        raise not_found()
    return row


def load_steps(conn: sqlite3.Connection, order: sqlite3.Row) -> list[sqlite3.Row]:
    """Roteiro congelado da ordem, por seq."""
    return conn.execute(
        "SELECT seq, machine_id, setup_minutes, minutes_per_unit FROM routing_steps"
        " WHERE product_id = ? AND version = ? ORDER BY seq",
        (order["product_id"], order["routing_version"]),
    ).fetchall()


def step_totals(conn: sqlite3.Connection, order_id: int) -> dict[int, tuple[int, int]]:
    """(good, scrap) das sessões finished de cada etapa da ordem."""
    order = get_order(conn, order_id)
    totals = {step["seq"]: (0, 0) for step in load_steps(conn, order)}
    rows = conn.execute(
        "SELECT seq, good, scrap FROM sessions WHERE order_id = ? AND status = 'finished'",
        (order_id,),
    )
    for row in rows:
        good, scrap = totals[row["seq"]]
        totals[row["seq"]] = (good + row["good"], scrap + row["scrap"])
    return totals


def order_dict(conn: sqlite3.Connection, order: sqlite3.Row) -> dict[str, Any]:
    totals = step_totals(conn, order["id"])
    started = {
        row["seq"]
        for row in conn.execute(
            "SELECT DISTINCT seq FROM sessions WHERE order_id = ? AND status <> 'reversed'",
            (order["id"],),
        )
    }
    steps = []
    # A etapa é done quando a anterior é done e o processado iguala o que ela entregou.
    target, previous_done = order["quantity"], True
    for row in load_steps(conn, order):
        good, scrap = totals[row["seq"]]
        done = previous_done and good + scrap == target
        status = "done" if done else "in_progress" if row["seq"] in started else "pending"
        steps.append({**dict(row), "good": good, "scrap": scrap, "status": status})
        target, previous_done = good, done
    reservations = conn.execute(
        "SELECT r.lot_id, l.product_id, r.quantity FROM reservations r"
        " JOIN lots l ON l.id = r.lot_id WHERE r.order_id = ?"
        " ORDER BY l.product_id, l.at, l.id",
        (order["id"],),
    )
    return {
        "id": order["id"],
        "product_id": order["product_id"],
        "quantity": order["quantity"],
        "due": order["due"],
        "priority": order["priority"],
        "status": order["status"],
        "bom_version": order["bom_version"],
        "routing_version": order["routing_version"],
        "good": steps[-1]["good"],
        "scrap": sum(step["scrap"] for step in steps),
        "steps": steps,
        "reservations": [dict(row) for row in reservations],
    }


@api.post("/api/orders", status=201)
def create_order(ctx: Ctx) -> dict[str, Any]:
    body = ctx.body()
    product_id = get_int(body, "product_id")
    quantity = get_int(body, "quantity", minimum=1)
    due = get_datetime(body, "due")
    priority = get_int(body, "priority", minimum=1, maximum=5)
    product = ctx.conn.execute("SELECT type FROM products WHERE id = ?", (product_id,)).fetchone()
    if product is None or product["type"] != "made":
        raise invalid()
    bom_version = products.latest_bom_version(ctx.conn, product_id)
    if bom_version is None:
        raise conflict("BOM_MISSING")
    routing_version = ctx.conn.execute(
        "SELECT MAX(version) FROM routing_versions WHERE product_id = ?", (product_id,)
    ).fetchone()[0]
    if routing_version is None:
        raise conflict("ROUTING_MISSING")
    order_id = ctx.conn.execute(
        "INSERT INTO orders (product_id, quantity, due, priority, status, bom_version,"
        " routing_version) VALUES (?, ?, ?, ?, 'draft', ?, ?)",
        (product_id, quantity, due, priority, bom_version, routing_version),
    ).lastrowid
    assert order_id is not None
    return order_dict(ctx.conn, get_order(ctx.conn, order_id))


@api.get("/api/orders")
def list_orders(ctx: Ctx) -> list[dict[str, Any]]:
    rows = ctx.conn.execute("SELECT * FROM orders ORDER BY id").fetchall()
    return [order_dict(ctx.conn, row) for row in rows]


@api.get("/api/orders/{id}")
def read_order(ctx: Ctx) -> dict[str, Any]:
    return order_dict(ctx.conn, get_order(ctx.conn, ctx.path_id("id")))


def _reserve(conn: sqlite3.Connection, order_id: int, component_id: int, needed: int) -> None:
    """Reserva em FIFO nos lotes não bloqueados; a transação desfaz tudo se faltar."""
    lots = conn.execute(
        "SELECT id, on_hand - reserved AS free FROM lots"
        " WHERE product_id = ? AND blocked = 0 AND on_hand > reserved ORDER BY at, id",
        (component_id,),
    ).fetchall()
    for lot in lots:
        taken = min(needed, lot["free"])
        conn.execute("UPDATE lots SET reserved = reserved + ? WHERE id = ?", (taken, lot["id"]))
        conn.execute("INSERT INTO reservations VALUES (?, ?, ?)", (order_id, lot["id"], taken))
        needed -= taken
        if not needed:
            return
    raise conflict("INSUFFICIENT_STOCK")


@api.post("/api/orders/{id}/release")
def release_order(ctx: Ctx) -> dict[str, Any]:
    order = get_order(ctx.conn, ctx.path_id("id"))
    if order["status"] != "draft":
        raise conflict("INVALID_STATE")
    items = ctx.conn.execute(
        "SELECT component_id, quantity FROM bom_items WHERE product_id = ? AND version = ?"
        " ORDER BY position",
        (order["product_id"], order["bom_version"]),
    ).fetchall()
    for item in items:
        needed = item["quantity"] * order["quantity"]
        _reserve(ctx.conn, order["id"], item["component_id"], needed)
    ctx.conn.execute("UPDATE orders SET status = 'released' WHERE id = ?", (order["id"],))
    return order_dict(ctx.conn, get_order(ctx.conn, order["id"]))


@api.post("/api/orders/{id}/cancel")
def cancel_order(ctx: Ctx) -> dict[str, Any]:
    order = get_order(ctx.conn, ctx.path_id("id"))
    if order["status"] not in ("draft", "released"):
        raise conflict("INVALID_STATE")
    reservations = ctx.conn.execute(
        "SELECT lot_id, quantity FROM reservations WHERE order_id = ?", (order["id"],)
    ).fetchall()
    ctx.conn.executemany(
        "UPDATE lots SET reserved = reserved - ? WHERE id = ?",
        [(row["quantity"], row["lot_id"]) for row in reservations],
    )
    ctx.conn.execute("DELETE FROM reservations WHERE order_id = ?", (order["id"],))
    ctx.conn.execute("UPDATE orders SET status = 'cancelled' WHERE id = ?", (order["id"],))
    return order_dict(ctx.conn, get_order(ctx.conn, order["id"]))
