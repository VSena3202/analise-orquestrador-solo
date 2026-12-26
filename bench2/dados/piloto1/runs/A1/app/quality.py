"""M6: inspeções, seriais e rastreabilidade."""

import re
import sqlite3
from typing import Any

from .core import Context, get, post
from .errors import conflict, not_found
from .stock import all_approved, set_blocked
from .validation import choice, moment, text, url_id, url_row

_SERIAL = re.compile(r"OP-([0-9]+)-([0-9]{4,18})")


def serial_code(order_id: int, piece: int) -> str:
    return f"OP-{order_id}-{piece:04d}"


def _find_serial(conn: sqlite3.Connection, serial: str) -> tuple[sqlite3.Row, int]:
    """Lote produzido e número da peça; 404 se o serial não existe."""
    match = _SERIAL.fullmatch(serial)
    if match is None:
        raise not_found()
    order_id, piece = url_id(match[1]), int(match[2])
    lot: sqlite3.Row | None = conn.execute(
        "SELECT * FROM lots WHERE order_id = ?", (order_id,)
    ).fetchone()
    if lot is None or not 1 <= piece <= lot["produced"] or serial_code(order_id, piece) != serial:
        raise not_found()
    return lot, piece


@get("/api/serials/{serial}")
def get_serial(ctx: Context) -> Any:
    lot, piece = _find_serial(ctx.conn, ctx.path["serial"])
    rows = ctx.conn.execute(
        "SELECT id, result, inspector, at FROM inspections"
        " WHERE lot_id = ? AND piece = ? ORDER BY id",
        (lot["id"], piece),
    )
    inspections = [dict(row) for row in rows]
    return {
        "serial": ctx.path["serial"],
        "product_id": lot["product_id"],
        "order_id": lot["order_id"],
        "lot_id": lot["id"],
        "status": inspections[-1]["result"] if inspections else "pending",
        "inspections": inspections,
    }


@post("/api/serials/{serial}/inspections")
def inspect(ctx: Context) -> Any:
    lot, piece = _find_serial(ctx.conn, ctx.path["serial"])
    data = ctx.json()
    result = choice(data, "result", ("approved", "rejected"))
    inspector, at = text(data, "inspector"), moment(data, "at")
    if result == "rejected" and lot["reserved"] > 0:
        raise conflict("LOT_RESERVED")
    inspection_id = ctx.conn.execute(
        "INSERT INTO inspections (lot_id, piece, result, inspector, at) VALUES (?, ?, ?, ?, ?)",
        (lot["id"], piece, result, inspector, at),
    ).lastrowid
    if result == "rejected":
        set_blocked(ctx.conn, lot["id"], True)
    elif all_approved(ctx.conn, lot):
        set_blocked(ctx.conn, lot["id"], False)
    return {"id": inspection_id, "result": result, "inspector": inspector, "at": at}


def _materials(
    conn: sqlite3.Connection, order_id: int, known: dict[int, list[dict[str, Any]]]
) -> list[dict[str, Any]]:
    if order_id not in known:
        rows = conn.execute(
            "SELECT l.product_id, l.id AS lot_id, l.lot, c.quantity, l.order_id"
            " FROM consumptions c JOIN lots l ON l.id = c.lot_id"
            " WHERE c.order_id = ? ORDER BY l.product_id, l.id",
            (order_id,),
        ).fetchall()
        known[order_id] = [
            {
                **dict(row),
                "materials": (
                    [] if row["order_id"] is None else _materials(conn, row["order_id"], known)
                ),
            }
            for row in rows
        ]
    return known[order_id]


@get("/api/trace/{serial}")
def trace(ctx: Context) -> Any:
    lot, _ = _find_serial(ctx.conn, ctx.path["serial"])
    return {
        "serial": ctx.path["serial"],
        "order_id": lot["order_id"],
        "materials": _materials(ctx.conn, lot["order_id"], {}),
    }


@get("/api/lots/{lot_id}/where-used")
def where_used(ctx: Context) -> Any:
    lot = url_row(ctx.conn, "lots", ctx.path["lot_id"])
    # UNION elimina repetições quando o lote chega por mais de um caminho.
    rows = ctx.conn.execute(
        """
        WITH RECURSIVE users (order_id) AS (
            SELECT order_id FROM consumptions WHERE lot_id = ?
            UNION
            SELECT c.order_id FROM users u
            JOIN lots l ON l.order_id = u.order_id
            JOIN consumptions c ON c.lot_id = l.id
        )
        SELECT l.order_id, l.produced FROM users u
        JOIN lots l ON l.order_id = u.order_id ORDER BY l.order_id
        """,
        (lot["id"],),
    )
    return {
        "serials": [
            serial_code(row["order_id"], piece)
            for row in rows
            for piece in range(1, row["produced"] + 1)
        ]
    }
