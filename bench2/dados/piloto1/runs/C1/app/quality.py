"""M6: inspeção de qualidade e rastreabilidade."""

import re
import sqlite3
from typing import Any

from app.errors import conflict, not_found
from app.http import Req, Router
from app.stock import all_approved, lot_in_url, set_blocked
from app.validation import MAX_INT, as_choice, as_datetime, as_text

router = Router()

_SERIAL = re.compile(r"OP-([1-9][0-9]{0,18})-([0-9]{4,19})")


def _format_serial(order_id: int, piece: int) -> str:
    return f"OP-{order_id}-{piece:04d}"


def _serial_in_url(req: Req) -> tuple[sqlite3.Row, int]:
    """Lote produzido e número da peça. O serial precisa estar na forma canônica."""
    serial = req.params["serial"]
    match = _SERIAL.fullmatch(serial)
    if match is None or int(match[1]) > MAX_INT:
        raise not_found()
    order_id, piece = int(match[1]), int(match[2])
    lot: sqlite3.Row | None = req.db.execute(
        "SELECT * FROM lots WHERE order_id = ?", (order_id,)
    ).fetchone()
    if lot is None or not 1 <= piece <= lot["produced"]:
        raise not_found()
    if _format_serial(order_id, piece) != serial:
        raise not_found()
    return lot, piece


@router.get("/api/serials/{serial}")
def get_serial(req: Req) -> Any:
    lot, piece = _serial_in_url(req)
    rows = req.db.execute(
        "SELECT id, result, inspector, at FROM inspections WHERE lot_id = ? AND piece = ?"
        " ORDER BY id",
        (lot["id"], piece),
    )
    inspections = [dict(row) for row in rows]
    return {
        "serial": req.params["serial"],
        "product_id": lot["product_id"],
        "order_id": lot["order_id"],
        "lot_id": lot["id"],
        "status": inspections[-1]["result"] if inspections else "pending",
        "inspections": inspections,
    }


@router.post("/api/serials/{serial}/inspections")
def inspect(req: Req) -> Any:
    db, (lot, piece) = req.db, _serial_in_url(req)
    result = as_choice(req.body.get("result"), ("approved", "rejected"))
    inspector = as_text(req.body.get("inspector"))
    at = as_datetime(req.body.get("at"))
    if result == "rejected" and lot["reserved"] > 0:
        raise conflict("LOT_RESERVED")
    inspection_id = db.execute(
        "INSERT INTO inspections (lot_id, piece, result, inspector, at) VALUES (?, ?, ?, ?, ?)",
        (lot["id"], piece, result, inspector, at),
    ).lastrowid
    if result == "rejected":
        set_blocked(db, lot["id"], True)
    elif all_approved(db, lot):
        set_blocked(db, lot["id"], False)
    return {"id": inspection_id, "result": result, "inspector": inspector, "at": at}


def _materials(db: sqlite3.Connection, order_id: int) -> list[dict[str, Any]]:
    rows = db.execute(
        "SELECT l.product_id, l.id AS lot_id, l.lot, m.quantity, l.order_id"
        " FROM order_materials m JOIN lots l ON l.id = m.lot_id"
        " WHERE m.order_id = ? AND m.consumed = 1 ORDER BY l.product_id, l.id",
        (order_id,),
    ).fetchall()
    return [
        {**dict(row), "materials": _materials(db, row["order_id"]) if row["order_id"] else []}
        for row in rows
    ]


@router.get("/api/trace/{serial}")
def trace(req: Req) -> Any:
    lot, _ = _serial_in_url(req)
    return {
        "serial": req.params["serial"],
        "order_id": lot["order_id"],
        "materials": _materials(req.db, lot["order_id"]),
    }


@router.get("/api/lots/{lot_id}/where-used")
def where_used(req: Req) -> Any:
    lot = lot_in_url(req)
    rows = req.db.execute(
        "WITH RECURSIVE used (lot_id, order_id, produced) AS ("
        " SELECT p.id, p.order_id, p.produced FROM order_materials m"
        " JOIN lots p ON p.order_id = m.order_id WHERE m.lot_id = ? AND m.consumed = 1"
        " UNION"
        " SELECT p.id, p.order_id, p.produced FROM used u"
        " JOIN order_materials m ON m.lot_id = u.lot_id AND m.consumed = 1"
        " JOIN lots p ON p.order_id = m.order_id)"
        " SELECT order_id, produced FROM used ORDER BY order_id",
        (lot["id"],),
    )
    return {
        "serials": [
            _format_serial(row["order_id"], piece)
            for row in rows
            for piece in range(1, row["produced"] + 1)
        ]
    }
