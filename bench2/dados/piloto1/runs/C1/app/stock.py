"""M2: estoque e lotes."""

import sqlite3
from typing import Any

from app.errors import conflict, invalid, not_found
from app.http import Req, Router
from app.products import product_in_body, product_in_url
from app.validation import MAX_INT, as_datetime, as_int, as_text

router = Router()


def find_lot(db: sqlite3.Connection, lot_id: int) -> sqlite3.Row | None:
    row: sqlite3.Row | None = db.execute("SELECT * FROM lots WHERE id = ?", (lot_id,)).fetchone()
    return row


def lot_in_url(req: Req) -> sqlite3.Row:
    lot = find_lot(req.db, req.path_int("lot_id"))
    if lot is None:
        raise not_found()
    return lot


def lot_view(lot: sqlite3.Row) -> dict[str, Any]:
    return {
        "lot_id": lot["id"],
        "product_id": lot["product_id"],
        "lot": lot["lot"],
        "on_hand": lot["on_hand"],
        "reserved": lot["reserved"],
        "blocked": bool(lot["blocked"]),
        "unit_cost": int(lot["unit_cost"]),
    }


def _current_view(db: sqlite3.Connection, lot_id: int) -> dict[str, Any]:
    lot = find_lot(db, lot_id)
    assert lot is not None
    return lot_view(lot)


def fifo_lots(db: sqlite3.Connection, product_id: int) -> list[sqlite3.Row]:
    return db.execute(
        "SELECT * FROM lots WHERE product_id = ? ORDER BY at, id", (product_id,)
    ).fetchall()


def set_blocked(db: sqlite3.Connection, lot_id: int, blocked: bool) -> None:
    db.execute("UPDATE lots SET blocked = ? WHERE id = ?", (int(blocked), lot_id))


def all_approved(db: sqlite3.Connection, lot: sqlite3.Row) -> bool:
    """A última inspeção de cada peça do lote produzido é uma aprovação."""
    approved = db.execute(
        "SELECT COUNT(*) FROM inspections WHERE result = 'approved' AND id IN"
        " (SELECT MAX(id) FROM inspections WHERE lot_id = ? GROUP BY piece)",
        (lot["id"],),
    ).fetchone()[0]
    return bool(approved == lot["produced"])


@router.post("/api/stock/receipts")
def receive(req: Req) -> Any:
    db, body = req.db, req.body
    product = product_in_body(db, body.get("product_id"))
    if product["type"] != "raw":
        raise invalid()
    code = as_text(body.get("lot"))
    quantity = as_int(body.get("quantity"))
    at = as_datetime(body.get("at"))
    unit_cost = body.get("unit_cost")
    unit_cost = product["unit_cost"] if unit_cost is None else as_int(unit_cost, 0)
    duplicate = db.execute(
        "SELECT 1 FROM lots WHERE product_id = ? AND lot = ?", (product["id"], code)
    ).fetchone()
    if duplicate:
        raise conflict("DUPLICATE_LOT")
    lot_id = db.execute(
        "INSERT INTO lots (product_id, lot, at, on_hand, unit_cost) VALUES (?, ?, ?, ?, ?)",
        (product["id"], code, at, quantity, str(unit_cost)),
    ).lastrowid
    assert lot_id is not None
    return _current_view(db, lot_id)


@router.get("/api/stock/{id}")
def get_stock(req: Req) -> Any:
    product = product_in_url(req)
    lots = [lot_view(lot) for lot in fifo_lots(req.db, product["id"])]
    return {
        "product_id": product["id"],
        "on_hand": sum(lot["on_hand"] for lot in lots),
        "reserved": sum(lot["reserved"] for lot in lots),
        "available": sum(lot["on_hand"] - lot["reserved"] for lot in lots if not lot["blocked"]),
        "lots": lots,
    }


@router.post("/api/stock/adjustments")
def adjust(req: Req) -> Any:
    db, body = req.db, req.body
    lot = find_lot(db, as_int(body.get("lot_id")))
    delta = as_int(body.get("delta"), -MAX_INT)
    reason = as_text(body.get("reason"))
    if lot is None or delta == 0 or lot["on_hand"] + delta > MAX_INT:
        raise invalid()
    if lot["on_hand"] + delta < lot["reserved"]:
        raise conflict("INSUFFICIENT_STOCK")
    db.execute("UPDATE lots SET on_hand = on_hand + ? WHERE id = ?", (delta, lot["id"]))
    db.execute(
        "INSERT INTO adjustments (lot_id, delta, reason) VALUES (?, ?, ?)",
        (lot["id"], delta, reason),
    )
    return _current_view(db, lot["id"])


@router.post("/api/lots/{lot_id}/block", 200)
def block(req: Req) -> Any:
    lot = lot_in_url(req)
    if lot["reserved"] > 0:
        raise conflict("LOT_RESERVED")
    set_blocked(req.db, lot["id"], True)
    return _current_view(req.db, lot["id"])


@router.post("/api/lots/{lot_id}/unblock", 200)
def unblock(req: Req) -> Any:
    lot = lot_in_url(req)
    if lot["blocked"] and lot["order_id"] is not None and not all_approved(req.db, lot):
        raise conflict("QUALITY_PENDING")
    set_blocked(req.db, lot["id"], False)
    return _current_view(req.db, lot["id"])
