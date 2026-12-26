"""Qualidade e rastreabilidade."""

import json
import re
import sqlite3
from typing import Any

from fastapi import Response

from app import costs, orders
from app.core import validation
from app.core.errors import conflict, not_found
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_SERIAL = re.compile(r"OP-([1-9][0-9]{0,17})-([0-9]{4,18})")


def create_lot(conn: sqlite3.Connection, order_id: int, good: int, at: str) -> None:
    """Cria o lote bloqueado da ordem que acabou de ficar done; sem peça boa, não há lote."""
    if good < 1:
        return
    conn.execute(
        "INSERT INTO lots (product_id, code, at, on_hand, reserved, blocked, unit_cost, order_id)"
        " SELECT product_id, ?, ?, ?, 0, 1, ?, id FROM orders WHERE id = ?",
        (f"OP-{order_id}", at, good, costs.order_cost(conn, order_id)["unit_cost"], order_id),
    )


def _serial(order_id: int, piece: int) -> str:
    return f"OP-{order_id}-{piece:04d}"


def _order_good(conn: sqlite3.Connection, order: sqlite3.Row) -> int:
    last_seq = orders.load_steps(conn, order)[-1]["seq"]
    return orders.step_totals(conn, order["id"]).get(last_seq, (0, 0))[0]


def _find_serial(conn: sqlite3.Connection, serial: str) -> tuple[sqlite3.Row, int, int]:
    """Devolve (ordem, peça, quantidade boa) ou 404."""
    match = _SERIAL.fullmatch(serial)
    if match is None:
        raise not_found()
    order_id, piece = int(match[1]), int(match[2])
    order = orders.get_order(conn, order_id)
    if order["status"] != "done" or serial != _serial(order_id, piece):
        raise not_found()
    good = _order_good(conn, order)
    if not 1 <= piece <= good:
        raise not_found()
    return order, piece, good


@api.get("/api/serials/{serial}")
def get_serial(ctx: Ctx) -> dict[str, Any]:
    order, piece, _ = _find_serial(ctx.conn, ctx.path["serial"])
    lot = ctx.conn.execute("SELECT id FROM lots WHERE order_id = ?", (order["id"],)).fetchone()
    inspections = [
        dict(row)
        for row in ctx.conn.execute(
            "SELECT id, result, inspector, at FROM inspections"
            " WHERE order_id = ? AND piece = ? ORDER BY id",
            (order["id"], piece),
        )
    ]
    return {
        "serial": ctx.path["serial"],
        "product_id": order["product_id"],
        "order_id": order["id"],
        "lot_id": lot["id"],
        "status": inspections[-1]["result"] if inspections else "pending",
        "inspections": inspections,
    }


@api.post("/api/serials/{serial}/inspections", status=201)
def inspect(ctx: Ctx) -> dict[str, Any]:
    order, piece, good = _find_serial(ctx.conn, ctx.path["serial"])
    body = ctx.body()
    result = validation.get_choice(body, "result", ("approved", "rejected"))
    inspector = validation.get_text(body, "inspector")
    at = validation.get_datetime(body, "at")
    lot = ctx.conn.execute(
        "SELECT id, reserved FROM lots WHERE order_id = ?", (order["id"],)
    ).fetchone()
    if result == "rejected" and lot["reserved"] > 0:
        raise conflict("LOT_RESERVED")
    cursor = ctx.conn.execute(
        "INSERT INTO inspections (order_id, piece, result, inspector, at) VALUES (?, ?, ?, ?, ?)",
        (order["id"], piece, result, inspector, at),
    )
    ctx.conn.execute(
        "INSERT INTO serial_status (order_id, piece, status) VALUES (?, ?, ?)"
        " ON CONFLICT (order_id, piece) DO UPDATE SET status = excluded.status",
        (order["id"], piece, result),
    )
    if result == "rejected":
        ctx.conn.execute("UPDATE lots SET blocked = 1 WHERE id = ?", (lot["id"],))
    else:
        approved = ctx.conn.execute(
            "SELECT COUNT(*) FROM serial_status WHERE order_id = ? AND status = 'approved'",
            (order["id"],),
        ).fetchone()[0]
        if approved == good:
            ctx.conn.execute("UPDATE lots SET blocked = 0 WHERE id = ?", (lot["id"],))
    return {"id": cursor.lastrowid, "result": result, "inspector": inspector, "at": at}


def _consumed(conn: sqlite3.Connection, order_id: int) -> list[sqlite3.Row]:
    return conn.execute(
        "SELECT l.product_id, l.id AS lot_id, l.code AS lot, c.quantity, l.order_id"
        " FROM consumptions c JOIN lots l ON l.id = c.lot_id"
        " WHERE c.order_id = ? ORDER BY l.product_id, l.id",
        (order_id,),
    ).fetchall()


def _materials_json(conn: sqlite3.Connection, root: int) -> str:
    """Composição em JSON, montada das folhas para a raiz, uma vez por ordem."""
    memo: dict[int | None, str] = {None: "[]"}
    rows: dict[int, list[sqlite3.Row]] = {}
    stack = [root]
    while stack:
        order_id = stack[-1]
        if order_id in memo:
            stack.pop()
            continue
        if order_id not in rows:
            rows[order_id] = _consumed(conn, order_id)
        pending = [row["order_id"] for row in rows[order_id] if row["order_id"] not in memo]
        if pending:
            stack.extend(pending)
            continue
        items = (
            f'{json.dumps(dict(row), ensure_ascii=False, separators=(",", ":"))[:-1]}'
            f',"materials":{memo[row["order_id"]]}}}'
            for row in rows[order_id]
        )
        memo[order_id] = f"[{','.join(items)}]"
        stack.pop()
    return memo[root]


@api.get("/api/trace/{serial}")
def trace(ctx: Ctx) -> Response:
    order, _, _ = _find_serial(ctx.conn, ctx.path["serial"])
    content = (
        f'{{"serial":{json.dumps(ctx.path["serial"])},"order_id":{order["id"]},'
        f'"materials":{_materials_json(ctx.conn, order["id"])}}}'
    )
    return Response(content.encode("utf-8"), media_type="application/json")


@api.get("/api/lots/{lot_id}/where-used")
def where_used(ctx: Ctx) -> dict[str, list[str]]:
    lot_id = ctx.path_id("lot_id")
    if ctx.conn.execute("SELECT 1 FROM lots WHERE id = ?", (lot_id,)).fetchone() is None:
        raise not_found()
    pending = [lot_id]
    found: set[int] = set()
    while pending:
        consumers = ctx.conn.execute(
            "SELECT c.order_id, l.id AS produced FROM consumptions c"
            " LEFT JOIN lots l ON l.order_id = c.order_id WHERE c.lot_id = ?",
            (pending.pop(),),
        )
        for row in consumers:
            # Só ordem concluída com peça boa tem lote e, portanto, seriais.
            if row["produced"] is not None and row["order_id"] not in found:
                found.add(row["order_id"])
                pending.append(row["produced"])
    return {
        "serials": [
            _serial(order_id, piece)
            for order_id in sorted(found)
            for piece in range(1, _order_good(ctx.conn, orders.get_order(ctx.conn, order_id)) + 1)
        ]
    }
