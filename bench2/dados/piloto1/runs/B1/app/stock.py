"""Estoque e lotes."""

import sqlite3
from typing import Any

from app.core import validation as v
from app.core.errors import conflict, invalid, not_found
from app.core.web import ApiRouter, Ctx
from app.products import get_product

api = ApiRouter()


def lot_dict(row: sqlite3.Row) -> dict[str, Any]:
    return {
        "lot_id": row["id"],
        "product_id": row["product_id"],
        "lot": row["code"],
        "on_hand": row["on_hand"],
        "reserved": row["reserved"],
        "blocked": bool(row["blocked"]),
        "unit_cost": row["unit_cost"],
    }


def _find_lot(conn: sqlite3.Connection, lot_id: int) -> sqlite3.Row | None:
    row: sqlite3.Row | None = conn.execute("SELECT * FROM lots WHERE id = ?", (lot_id,)).fetchone()
    return row


def _get_lot(conn: sqlite3.Connection, lot_id: int) -> sqlite3.Row:
    row = _find_lot(conn, lot_id)
    if row is None:
        raise not_found()
    return row


@api.post("/api/stock/receipts", status=201)
def receive(ctx: Ctx) -> Any:
    body = ctx.body()
    product_id = v.get_int(body, "product_id")
    code = v.get_text(body, "lot")
    quantity = v.get_int(body, "quantity", minimum=1)
    at = v.get_datetime(body, "at")
    unit_cost = v.get_int(body, "unit_cost", minimum=0) if "unit_cost" in body else None
    product = ctx.conn.execute(
        "SELECT type, unit_cost FROM products WHERE id = ?", (product_id,)
    ).fetchone()
    if product is None or product["type"] != "raw":
        raise invalid()
    if ctx.conn.execute(
        "SELECT 1 FROM lots WHERE product_id = ? AND code = ?", (product_id, code)
    ).fetchone():
        raise conflict("DUPLICATE_LOT")
    cursor = ctx.conn.execute(
        "INSERT INTO lots (product_id, code, at, on_hand, reserved, blocked, unit_cost)"
        " VALUES (?, ?, ?, ?, 0, 0, ?)",
        (product_id, code, at, quantity, product["unit_cost"] if unit_cost is None else unit_cost),
    )
    assert cursor.lastrowid is not None
    return lot_dict(_get_lot(ctx.conn, cursor.lastrowid))


@api.get("/api/stock/{product_id}")
def show_stock(ctx: Ctx) -> Any:
    product_id = get_product(ctx.conn, ctx.path_id("product_id"))["id"]
    rows = ctx.conn.execute(
        "SELECT * FROM lots WHERE product_id = ? ORDER BY at, id", (product_id,)
    ).fetchall()
    return {
        "product_id": product_id,
        "on_hand": sum(row["on_hand"] for row in rows),
        "reserved": sum(row["reserved"] for row in rows),
        "available": sum(row["on_hand"] - row["reserved"] for row in rows if not row["blocked"]),
        "lots": [lot_dict(row) for row in rows],
    }


@api.post("/api/stock/adjustments", status=201)
def adjust(ctx: Ctx) -> Any:
    body = ctx.body()
    lot_id = v.get_int(body, "lot_id")
    delta = v.get_int(body, "delta")
    reason = v.get_text(body, "reason")
    lot = _find_lot(ctx.conn, lot_id)
    if delta == 0 or lot is None:
        raise invalid()
    on_hand = lot["on_hand"] + delta
    if on_hand < lot["reserved"]:
        raise conflict("INSUFFICIENT_STOCK")
    ctx.conn.execute("UPDATE lots SET on_hand = ? WHERE id = ?", (on_hand, lot_id))
    ctx.conn.execute(
        "INSERT INTO stock_adjustments (lot_id, delta, reason) VALUES (?, ?, ?)",
        (lot_id, delta, reason),
    )
    return lot_dict(_get_lot(ctx.conn, lot_id))


def _set_blocked(conn: sqlite3.Connection, lot_id: int, blocked: bool) -> dict[str, Any]:
    conn.execute("UPDATE lots SET blocked = ? WHERE id = ?", (int(blocked), lot_id))
    return lot_dict(_get_lot(conn, lot_id))


def _quality_pending(conn: sqlite3.Connection, order_id: int) -> bool:
    """Há peça boa da ordem sem aprovação."""
    good = conn.execute(
        "SELECT COALESCE(SUM(s.good), 0) FROM sessions s JOIN orders o ON o.id = s.order_id"
        " WHERE o.id = ? AND s.status = 'finished' AND s.seq ="
        " (SELECT MAX(seq) FROM routing_steps r"
        "  WHERE r.product_id = o.product_id AND r.version = o.routing_version)",
        (order_id,),
    ).fetchone()[0]
    approved = conn.execute(
        "SELECT COUNT(*) FROM serial_status"
        " WHERE order_id = ? AND status = 'approved' AND piece <= ?",
        (order_id, good),
    ).fetchone()[0]
    return bool(approved < good)


@api.post("/api/lots/{lot_id}/block")
def block(ctx: Ctx) -> Any:
    lot = _get_lot(ctx.conn, ctx.path_id("lot_id"))
    if not lot["blocked"] and lot["reserved"] > 0:
        raise conflict("LOT_RESERVED")
    return _set_blocked(ctx.conn, lot["id"], True)


@api.post("/api/lots/{lot_id}/unblock")
def unblock(ctx: Ctx) -> Any:
    lot = _get_lot(ctx.conn, ctx.path_id("lot_id"))
    if lot["blocked"] and lot["order_id"] is not None:
        if _quality_pending(ctx.conn, lot["order_id"]):
            raise conflict("QUALITY_PENDING")
    return _set_blocked(ctx.conn, lot["id"], False)
