"""M2: estoque e lotes."""

import sqlite3
from typing import Any

from .core import Context, get, post
from .errors import conflict, invalid
from .validation import body_row, fetch, integer, moment, text, url_row


def lot_view(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "lot_id": row["id"],
        "product_id": row["product_id"],
        "lot": row["lot"],
        "on_hand": row["on_hand"],
        "reserved": row["reserved"],
        "blocked": bool(row["blocked"]),
        "unit_cost": row["unit_cost"],
    }


def current_lot(conn: sqlite3.Connection, lot_id: int) -> dict[str, Any]:
    row = fetch(conn, "lots", lot_id)
    assert row is not None
    return lot_view(row)


def fifo_lots(conn: sqlite3.Connection, product_id: int) -> list[sqlite3.Row]:
    return conn.execute(
        "SELECT * FROM lots WHERE product_id = ? ORDER BY at, id", (product_id,)
    ).fetchall()


def set_balance(conn: sqlite3.Connection, lot_id: int, on_hand: int, reserved: int) -> None:
    conn.execute(
        "UPDATE lots SET on_hand = ?, reserved = ? WHERE id = ?", (on_hand, reserved, lot_id)
    )


def set_blocked(conn: sqlite3.Connection, lot_id: int, blocked: bool) -> None:
    conn.execute("UPDATE lots SET blocked = ? WHERE id = ?", (int(blocked), lot_id))


def all_approved(conn: sqlite3.Connection, lot: sqlite3.Row) -> bool:
    """Se todo serial do lote tem aprovação como última inspeção."""
    approved = conn.execute(
        "SELECT COUNT(*) FROM inspections WHERE result = 'approved' AND id IN"
        " (SELECT MAX(id) FROM inspections WHERE lot_id = ? GROUP BY piece)",
        (lot["id"],),
    ).fetchone()[0]
    return bool(approved == lot["produced"])


@post("/api/stock/receipts")
def receive(ctx: Context) -> Any:
    data = ctx.json()
    product = body_row(ctx.conn, "products", data, "product_id")
    code = text(data, "lot")
    quantity = integer(data, "quantity", 1)
    at = moment(data, "at")
    if product["type"] != "raw":
        raise invalid()
    unit_cost = product["unit_cost"]
    if data.get("unit_cost") is not None:
        unit_cost = integer(data, "unit_cost", 0)
    repeated = ctx.conn.execute(
        "SELECT 1 FROM lots WHERE product_id = ? AND lot = ?", (product["id"], code)
    ).fetchone()
    if repeated:
        raise conflict("DUPLICATE_LOT")
    lot_id = ctx.conn.execute(
        "INSERT INTO lots (product_id, lot, at, on_hand, unit_cost) VALUES (?, ?, ?, ?, ?)",
        (product["id"], code, at, quantity, unit_cost),
    ).lastrowid
    assert lot_id is not None
    return current_lot(ctx.conn, lot_id)


@get("/api/stock/{product_id}")
def get_stock(ctx: Context) -> Any:
    product = url_row(ctx.conn, "products", ctx.path["product_id"])
    lots = [lot_view(row) for row in fifo_lots(ctx.conn, product["id"])]
    return {
        "product_id": product["id"],
        "on_hand": sum(lot["on_hand"] for lot in lots),
        "reserved": sum(lot["reserved"] for lot in lots),
        "available": sum(lot["on_hand"] - lot["reserved"] for lot in lots if not lot["blocked"]),
        "lots": lots,
    }


@post("/api/stock/adjustments")
def adjust(ctx: Context) -> Any:
    data = ctx.json()
    lot = body_row(ctx.conn, "lots", data, "lot_id")
    delta = integer(data, "delta")
    reason = text(data, "reason")
    if delta == 0:
        raise invalid()
    on_hand = lot["on_hand"] + delta
    if on_hand < lot["reserved"]:
        raise conflict("INSUFFICIENT_STOCK")
    set_balance(ctx.conn, lot["id"], on_hand, lot["reserved"])
    ctx.conn.execute(
        "INSERT INTO adjustments (lot_id, delta, reason) VALUES (?, ?, ?)",
        (lot["id"], delta, reason),
    )
    return current_lot(ctx.conn, lot["id"])


@post("/api/lots/{lot_id}/block", 200)
def block(ctx: Context) -> Any:
    lot = url_row(ctx.conn, "lots", ctx.path["lot_id"])
    if lot["reserved"] > 0:
        raise conflict("LOT_RESERVED")
    set_blocked(ctx.conn, lot["id"], True)
    return current_lot(ctx.conn, lot["id"])


@post("/api/lots/{lot_id}/unblock", 200)
def unblock(ctx: Context) -> Any:
    lot = url_row(ctx.conn, "lots", ctx.path["lot_id"])
    if lot["blocked"] and lot["order_id"] is not None and not all_approved(ctx.conn, lot):
        raise conflict("QUALITY_PENDING")
    set_blocked(ctx.conn, lot["id"], False)
    return current_lot(ctx.conn, lot["id"])
