"""M4: apontamento de produção."""

import sqlite3
from typing import Any

from .clock import to_minutes
from .core import Context, post
from .costs import order_cost
from .errors import conflict, invalid, not_found
from .orders import consume_reservations, order_steps, set_order_status
from .validation import fetch, integer, moment, text, url_id, url_row

OPEN = ("running", "paused")


def session_view(conn: sqlite3.Connection, session_id: int) -> dict[str, Any]:
    row = fetch(conn, "sessions", session_id)
    assert row is not None
    return {
        "id": row["id"],
        "order_id": row["order_id"],
        "seq": row["seq"],
        "operator": row["operator"],
        "rework": bool(row["rework"]),
        "status": row["status"],
        "started_at": row["started_at"],
        "finished_at": row["finished_at"],
        "worked_minutes": row["worked_minutes"],
        "good": row["good"],
        "scrap": row["scrap"],
    }


def _has_open_session(conn: sqlite3.Connection, column: str, value: Any) -> bool:
    found = conn.execute(
        f"SELECT 1 FROM sessions WHERE {column} = ? AND status IN ('running', 'paused')", (value,)
    )
    return found.fetchone() is not None


@post("/api/orders/{id}/steps/{seq}/start")
def start(ctx: Context) -> Any:
    conn = ctx.conn
    order = url_row(conn, "orders", ctx.path["id"])
    seq = url_id(ctx.path["seq"])
    steps = order_steps(conn, order)
    if seq > len(steps):
        raise not_found()
    step = steps[seq - 1]

    data = ctx.json()
    operator = text(data, "operator")
    at = moment(data, "at")
    rework = data.get("rework", False)
    if not isinstance(rework, bool):
        raise invalid()

    if order["status"] not in ("released", "in_progress"):
        raise conflict("INVALID_STATE")
    if step.status == "done" and not rework:
        raise conflict("INVALID_STATE")
    if _has_open_session(conn, "operator_key", operator.casefold()):
        raise conflict("OPERATOR_BUSY")
    if _has_open_session(conn, "machine_id", step.machine_id):
        raise conflict("MACHINE_BUSY")
    if (step.processed if rework else step.remaining) < 1:
        raise conflict("STEP_NOT_READY")

    if order["status"] == "released":
        consume_reservations(conn, order["id"])
        set_order_status(conn, order["id"], "in_progress")
    session_id = conn.execute(
        "INSERT INTO sessions (order_id, seq, machine_id, operator, operator_key, rework,"
        " status, started_at, last_event_at) VALUES (?, ?, ?, ?, ?, ?, 'running', ?, ?)",
        (order["id"], seq, step.machine_id, operator, operator.casefold(), int(rework), at, at),
    ).lastrowid
    assert session_id is not None
    return session_view(conn, session_id)


def _event_time(data: dict[str, Any], session: sqlite3.Row) -> str:
    at = moment(data, "at")
    if at < session["last_event_at"]:
        raise invalid()
    return at


def _record_event(conn: sqlite3.Connection, session: sqlite3.Row, status: str, at: str) -> None:
    """Muda o status e, se a sessão estava rodando, fecha o trecho trabalhado."""
    if session["status"] == "running":
        conn.execute(
            "INSERT INTO work_intervals VALUES (?, ?, ?)",
            (session["id"], to_minutes(session["last_event_at"]), to_minutes(at)),
        )
    conn.execute(
        "UPDATE sessions SET status = ?, last_event_at = ? WHERE id = ?",
        (status, at, session["id"]),
    )


def _save_reason(conn: sqlite3.Connection, session_id: int, event: str, reason: str) -> None:
    conn.execute(
        "INSERT INTO session_reasons (session_id, event, reason) VALUES (?, ?, ?)",
        (session_id, event, reason),
    )


@post("/api/sessions/{id}/pause", 200)
def pause(ctx: Context) -> Any:
    session = url_row(ctx.conn, "sessions", ctx.path["id"])
    data = ctx.json()
    at, reason = _event_time(data, session), text(data, "reason")
    if session["status"] != "running":
        raise conflict("INVALID_STATE")
    _record_event(ctx.conn, session, "paused", at)
    _save_reason(ctx.conn, session["id"], "pause", reason)
    return session_view(ctx.conn, session["id"])


@post("/api/sessions/{id}/resume", 200)
def resume(ctx: Context) -> Any:
    session = url_row(ctx.conn, "sessions", ctx.path["id"])
    at = _event_time(ctx.json(), session)
    if session["status"] != "paused":
        raise conflict("INVALID_STATE")
    _record_event(ctx.conn, session, "running", at)
    return session_view(ctx.conn, session["id"])


def _session_order(conn: sqlite3.Connection, session: sqlite3.Row) -> sqlite3.Row:
    order = fetch(conn, "orders", session["order_id"])
    assert order is not None
    return order


@post("/api/sessions/{id}/finish", 200)
def finish(ctx: Context) -> Any:
    conn = ctx.conn
    session = url_row(conn, "sessions", ctx.path["id"])
    data = ctx.json()
    at = _event_time(data, session)
    good, scrap = integer(data, "good", 0), integer(data, "scrap", 0)
    if session["rework"] and (good or scrap):
        raise invalid()
    if session["status"] not in OPEN:
        raise conflict("INVALID_STATE")
    order = _session_order(conn, session)
    if good + scrap > order_steps(conn, order)[session["seq"] - 1].remaining:
        raise conflict("QUANTITY_EXCEEDED")

    _record_event(conn, session, "finished", at)
    conn.execute(
        "UPDATE sessions SET finished_at = ?, good = ?, scrap = ?, worked_minutes ="
        " (SELECT COALESCE(SUM(end - start), 0) FROM work_intervals WHERE session_id = ?)"
        " WHERE id = ?",
        (at, good, scrap, session["id"], session["id"]),
    )
    _complete_order(conn, order, at)
    return session_view(conn, session["id"])


def _complete_order(conn: sqlite3.Connection, order: sqlite3.Row, at: str) -> None:
    """Conclui a ordem, se for o caso, e cria o lote produzido (M6).

    Só o finish pode concluir: um estorno nunca torna done uma etapa que
    não era, pois apenas reduz o que ela processou.
    """
    steps = order_steps(conn, order)
    if any(step.status != "done" or step.has_open for step in steps):
        return
    set_order_status(conn, order["id"], "done")
    good = steps[-1].good
    if good:
        conn.execute(
            "INSERT INTO lots"
            " (product_id, lot, at, on_hand, blocked, unit_cost, order_id, produced)"
            " VALUES (?, ?, ?, ?, 1, ?, ?, ?)",
            (
                order["product_id"],
                f"OP-{order['id']}",
                at,
                good,
                order_cost(conn, order["id"], good)["unit_cost"],
                order["id"],
                good,
            ),
        )


@post("/api/sessions/{id}/reverse", 200)
def reverse(ctx: Context) -> Any:
    conn = ctx.conn
    session = url_row(conn, "sessions", ctx.path["id"])
    reason = text(ctx.json(), "reason")
    order = _session_order(conn, session)
    if session["status"] != "finished" or order["status"] != "in_progress":
        raise conflict("INVALID_STATE")
    steps = order_steps(conn, order)
    if session["seq"] < len(steps):
        step, following = steps[session["seq"] - 1], steps[session["seq"]]
        if following.has_open or step.good - session["good"] < following.processed:
            raise conflict("REVERSAL_BLOCKED")
    conn.execute("UPDATE sessions SET status = 'reversed' WHERE id = ?", (session["id"],))
    _save_reason(conn, session["id"], "reverse", reason)
    return session_view(conn, session["id"])
