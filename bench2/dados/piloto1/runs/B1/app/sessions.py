"""Apontamento."""

import sqlite3
from typing import Any

from app import orders, quality
from app.core.errors import conflict, invalid, not_found
from app.core.timeutil import to_minutes
from app.core.validation import get_bool, get_datetime, get_int, get_text
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_OPEN = ("running", "paused")


def _get_session(conn: sqlite3.Connection, session_id: int) -> sqlite3.Row:
    row: sqlite3.Row | None = conn.execute(
        "SELECT * FROM sessions WHERE id = ?", (session_id,)
    ).fetchone()
    if row is None:
        raise not_found()
    return row


def _session_dict(conn: sqlite3.Connection, session_id: int) -> dict[str, Any]:
    row = _get_session(conn, session_id)
    keys = (
        "id order_id seq operator rework status started_at finished_at worked_minutes good scrap"
    ).split()
    return {key: bool(row[key]) if key == "rework" else row[key] for key in keys}


def _log(
    conn: sqlite3.Connection,
    session_id: int,
    kind: str,
    at: str | None = None,
    reason: str | None = None,
) -> None:
    conn.execute(
        "INSERT INTO session_events (session_id, kind, at, reason) VALUES (?, ?, ?, ?)",
        (session_id, kind, at, reason),
    )


def _open_segment(conn: sqlite3.Connection, session_id: int, at: str) -> None:
    conn.execute("INSERT INTO session_segments (session_id, start) VALUES (?, ?)", (session_id, at))


def _close_segment(conn: sqlite3.Connection, session_id: int, at: str) -> None:
    """Sem efeito se a sessão estiver pausada."""
    conn.execute(
        'UPDATE session_segments SET "end" = ? WHERE session_id = ? AND "end" IS NULL',
        (at, session_id),
    )


def _event_time(body: dict[str, Any], session: sqlite3.Row) -> str:
    at = get_datetime(body, "at")
    if at < session["last_event_at"]:
        raise invalid()
    return at


def _consume_reservations(conn: sqlite3.Connection, order_id: int) -> None:
    reservations = conn.execute(
        "SELECT lot_id, quantity FROM reservations WHERE order_id = ?", (order_id,)
    ).fetchall()
    for row in reservations:
        conn.execute(
            "UPDATE lots SET on_hand = on_hand - ?, reserved = reserved - ? WHERE id = ?",
            (row["quantity"], row["quantity"], row["lot_id"]),
        )
        conn.execute(
            "INSERT INTO consumptions VALUES (?, ?, ?)", (order_id, row["lot_id"], row["quantity"])
        )
    conn.execute("DELETE FROM reservations WHERE order_id = ?", (order_id,))


@api.post("/api/orders/{id}/steps/{seq}/start", status=201)
def start_session(ctx: Ctx) -> dict[str, Any]:
    conn = ctx.conn
    order = orders.get_order(conn, ctx.path_id("id"))
    seq = ctx.path_id("seq")
    steps = orders.order_dict(conn, order)["steps"]
    if not 1 <= seq <= len(steps):
        raise not_found()
    step = steps[seq - 1]
    body = ctx.body()
    operator = get_text(body, "operator")
    at = get_datetime(body, "at")
    rework = get_bool(body, "rework", False)
    operator_key = operator.casefold()

    if order["status"] not in ("released", "in_progress") or (
        step["status"] == "done" and not rework
    ):
        raise conflict("INVALID_STATE")
    for column, value, code in (
        ("operator_key", operator_key, "OPERATOR_BUSY"),
        ("machine_id", step["machine_id"], "MACHINE_BUSY"),
    ):
        busy = conn.execute(
            f"SELECT 1 FROM sessions WHERE {column} = ? AND status IN (?, ?)", (value, *_OPEN)
        ).fetchone()
        if busy is not None:
            raise conflict(code)
    processed = step["good"] + step["scrap"]
    if rework:
        ready = processed >= 1
    else:
        ready = seq == 1 or steps[seq - 2]["good"] > processed
    if not ready:
        raise conflict("STEP_NOT_READY")

    if order["status"] == "released":
        _consume_reservations(conn, order["id"])
        conn.execute("UPDATE orders SET status = 'in_progress' WHERE id = ?", (order["id"],))
    session_id = conn.execute(
        "INSERT INTO sessions (order_id, seq, machine_id, operator, operator_key, rework,"
        " status, started_at, last_event_at) VALUES (?, ?, ?, ?, ?, ?, 'running', ?, ?)",
        (order["id"], seq, step["machine_id"], operator, operator_key, rework, at, at),
    ).lastrowid
    assert session_id is not None
    _open_segment(conn, session_id, at)
    _log(conn, session_id, "start", at)
    return _session_dict(conn, session_id)


@api.post("/api/sessions/{id}/pause")
def pause_session(ctx: Ctx) -> dict[str, Any]:
    session = _get_session(ctx.conn, ctx.path_id("id"))
    body = ctx.body()
    at = _event_time(body, session)
    reason = get_text(body, "reason")
    if session["status"] != "running":
        raise conflict("INVALID_STATE")
    _close_segment(ctx.conn, session["id"], at)
    ctx.conn.execute(
        "UPDATE sessions SET status = 'paused', last_event_at = ? WHERE id = ?",
        (at, session["id"]),
    )
    _log(ctx.conn, session["id"], "pause", at, reason)
    return _session_dict(ctx.conn, session["id"])


@api.post("/api/sessions/{id}/resume")
def resume_session(ctx: Ctx) -> dict[str, Any]:
    session = _get_session(ctx.conn, ctx.path_id("id"))
    at = _event_time(ctx.body(), session)
    if session["status"] != "paused":
        raise conflict("INVALID_STATE")
    _open_segment(ctx.conn, session["id"], at)
    ctx.conn.execute(
        "UPDATE sessions SET status = 'running', last_event_at = ? WHERE id = ?",
        (at, session["id"]),
    )
    _log(ctx.conn, session["id"], "resume", at)
    return _session_dict(ctx.conn, session["id"])


def _complete_order(conn: sqlite3.Connection, order_id: int, at: str) -> None:
    """Conclui a ordem se todas as etapas são done e não há sessão aberta."""
    data = orders.order_dict(conn, orders.get_order(conn, order_id))
    if any(step["status"] != "done" for step in data["steps"]):
        return
    still_open = conn.execute(
        "SELECT 1 FROM sessions WHERE order_id = ? AND status IN (?, ?)", (order_id, *_OPEN)
    ).fetchone()
    if still_open is not None:
        return
    conn.execute("UPDATE orders SET status = 'done' WHERE id = ?", (order_id,))
    if data["good"] >= 1:
        quality.create_lot(conn, order_id, data["good"], at)


@api.post("/api/sessions/{id}/finish")
def finish_session(ctx: Ctx) -> dict[str, Any]:
    conn = ctx.conn
    session = _get_session(conn, ctx.path_id("id"))
    body = ctx.body()
    at = _event_time(body, session)
    good = get_int(body, "good", minimum=0)
    scrap = get_int(body, "scrap", minimum=0)
    if session["rework"] and (good or scrap):
        raise invalid()
    if session["status"] not in _OPEN:
        raise conflict("INVALID_STATE")
    order = orders.get_order(conn, session["order_id"])
    totals = orders.step_totals(conn, order["id"])
    seq = session["seq"]
    available = order["quantity"] if seq == 1 else totals[seq - 1][0]
    if good + scrap > available - sum(totals[seq]):
        raise conflict("QUANTITY_EXCEEDED")

    _close_segment(conn, session["id"], at)
    segments = conn.execute(
        'SELECT start, "end" FROM session_segments WHERE session_id = ?', (session["id"],)
    )
    worked = sum(to_minutes(row["end"]) - to_minutes(row["start"]) for row in segments)
    conn.execute(
        "UPDATE sessions SET status = 'finished', last_event_at = ?, finished_at = ?,"
        " worked_minutes = ?, good = ?, scrap = ? WHERE id = ?",
        (at, at, worked, good, scrap, session["id"]),
    )
    _log(conn, session["id"], "finish", at)
    _complete_order(conn, order["id"], at)
    return _session_dict(conn, session["id"])


@api.post("/api/sessions/{id}/reverse")
def reverse_session(ctx: Ctx) -> dict[str, Any]:
    conn = ctx.conn
    session = _get_session(conn, ctx.path_id("id"))
    reason = get_text(ctx.body(), "reason")
    order = orders.get_order(conn, session["order_id"])
    if session["status"] != "finished" or order["status"] != "in_progress":
        raise conflict("INVALID_STATE")
    totals = orders.step_totals(conn, order["id"])
    following = session["seq"] + 1
    if following in totals:
        next_open = conn.execute(
            "SELECT 1 FROM sessions WHERE order_id = ? AND seq = ? AND status IN (?, ?)",
            (order["id"], following, *_OPEN),
        ).fetchone()
        remaining = totals[session["seq"]][0] - session["good"]
        if next_open is not None or remaining < sum(totals[following]):
            raise conflict("REVERSAL_BLOCKED")
    # Estornar só reduz o processado, portanto nunca conclui a ordem.
    conn.execute(
        "UPDATE sessions SET status = 'reversed', reverse_reason = ? WHERE id = ?",
        (reason, session["id"]),
    )
    _log(conn, session["id"], "reverse", reason=reason)
    return _session_dict(conn, session["id"])
