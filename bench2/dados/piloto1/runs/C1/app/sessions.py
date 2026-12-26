"""M4: apontamento de produção."""

import sqlite3
from typing import Any

from app.costs import order_cost
from app.errors import conflict, invalid, not_found
from app.http import Req, Router
from app.orders import (
    consume_reservations,
    get_existing_order,
    order_in_url,
    order_steps,
    set_status,
)
from app.timeutil import to_minutes
from app.validation import as_datetime, as_int, as_text

router = Router()

OPEN = ("running", "paused")


def _find_session(db: sqlite3.Connection, session_id: int | None) -> sqlite3.Row | None:
    row: sqlite3.Row | None = db.execute(
        "SELECT * FROM sessions WHERE id = ?", (session_id,)
    ).fetchone()
    return row


def _session_in_url(req: Req) -> sqlite3.Row:
    session = _find_session(req.db, req.path_int("id"))
    if session is None:
        raise not_found()
    return session


def _session_view(db: sqlite3.Connection, session_id: int | None) -> dict[str, Any]:
    session = _find_session(db, session_id)
    assert session is not None
    fields = (
        "id", "order_id", "seq", "operator", "rework", "status", "started_at", "finished_at",
        "worked_minutes", "good", "scrap",
    )  # fmt: skip
    return {**{field: session[field] for field in fields}, "rework": bool(session["rework"])}


def _has_open(db: sqlite3.Connection, column: str, value: Any) -> bool:
    found = db.execute(
        f"SELECT 1 FROM sessions WHERE {column} = ? AND status IN ('running', 'paused')", (value,)
    ).fetchone()
    return found is not None


def _event_time(req: Req, session: sqlite3.Row) -> str:
    at = as_datetime(req.body.get("at"))
    if at < session["last_event_at"]:
        raise invalid()
    return at


def _open_period(db: sqlite3.Connection, session_id: int | None, at: str) -> None:
    db.execute("INSERT INTO work_periods (session_id, start_at) VALUES (?, ?)", (session_id, at))


def _close_period(db: sqlite3.Connection, session_id: int, at: str) -> None:
    db.execute(
        "UPDATE work_periods SET end_at = ? WHERE session_id = ? AND end_at IS NULL",
        (at, session_id),
    )


@router.post("/api/orders/{id}/steps/{seq}/start")
def start(req: Req) -> Any:
    db, order = req.db, order_in_url(req)
    steps = order_steps(db, order)
    seq = req.path_int("seq")
    if seq > len(steps):
        raise not_found()
    step = steps[seq - 1]

    operator = as_text(req.body.get("operator"))
    at = as_datetime(req.body.get("at"))
    rework = req.body.get("rework", False)
    if not isinstance(rework, bool):
        raise invalid()

    if order["status"] not in ("released", "in_progress"):
        raise conflict("INVALID_STATE")
    if step.status == "done" and not rework:
        raise conflict("INVALID_STATE")
    operator_key = operator.casefold()
    if _has_open(db, "operator_key", operator_key):
        raise conflict("OPERATOR_BUSY")
    if _has_open(db, "machine_id", step.machine_id):
        raise conflict("MACHINE_BUSY")
    if (step.processed if rework else step.remaining) < 1:
        raise conflict("STEP_NOT_READY")

    if order["status"] == "released":
        consume_reservations(db, order["id"])
        set_status(db, order["id"], "in_progress")
    session_id = db.execute(
        "INSERT INTO sessions (order_id, seq, machine_id, operator, operator_key, rework,"
        " status, started_at, last_event_at) VALUES (?, ?, ?, ?, ?, ?, 'running', ?, ?)",
        (order["id"], seq, step.machine_id, operator, operator_key, int(rework), at, at),
    ).lastrowid
    _open_period(db, session_id, at)
    return _session_view(db, session_id)


@router.post("/api/sessions/{id}/pause", 200)
def pause(req: Req) -> Any:
    db, session = req.db, _session_in_url(req)
    at = _event_time(req, session)
    reason = as_text(req.body.get("reason"))
    if session["status"] != "running":
        raise conflict("INVALID_STATE")
    _close_period(db, session["id"], at)
    db.execute(
        "UPDATE sessions SET status = 'paused', last_event_at = ?, pause_reason = ? WHERE id = ?",
        (at, reason, session["id"]),
    )
    return _session_view(db, session["id"])


@router.post("/api/sessions/{id}/resume", 200)
def resume(req: Req) -> Any:
    db, session = req.db, _session_in_url(req)
    at = _event_time(req, session)
    if session["status"] != "paused":
        raise conflict("INVALID_STATE")
    _open_period(db, session["id"], at)
    db.execute(
        "UPDATE sessions SET status = 'running', last_event_at = ? WHERE id = ?",
        (at, session["id"]),
    )
    return _session_view(db, session["id"])


@router.post("/api/sessions/{id}/finish", 200)
def finish(req: Req) -> Any:
    db, session = req.db, _session_in_url(req)
    at = _event_time(req, session)
    good = as_int(req.body.get("good"), 0)
    scrap = as_int(req.body.get("scrap"), 0)
    if session["rework"] and (good or scrap):
        raise invalid()
    if session["status"] not in OPEN:
        raise conflict("INVALID_STATE")
    order = get_existing_order(db, session["order_id"])
    if good + scrap > order_steps(db, order)[session["seq"] - 1].remaining:
        raise conflict("QUANTITY_EXCEEDED")

    _close_period(db, session["id"], at)  # sem efeito se a sessão está pausada
    periods = db.execute(
        "SELECT start_at, end_at FROM work_periods WHERE session_id = ?", (session["id"],)
    )
    worked = sum(to_minutes(row["end_at"]) - to_minutes(row["start_at"]) for row in periods)
    db.execute(
        "UPDATE sessions SET status = 'finished', last_event_at = ?, finished_at = ?,"
        " worked_minutes = ?, good = ?, scrap = ? WHERE id = ?",
        (at, at, worked, good, scrap, session["id"]),
    )
    _complete_order(db, order, at)
    return _session_view(db, session["id"])


def _complete_order(db: sqlite3.Connection, order: sqlite3.Row, at: str) -> None:
    """Conclui a ordem, se for o caso, e cria o lote produzido (M6)."""
    steps = order_steps(db, order)
    if any(step.status != "done" or step.has_open for step in steps):
        return
    set_status(db, order["id"], "done")
    good = steps[-1].good
    if good:
        unit_cost = order_cost(db, order["id"], good)["unit_cost"]
        db.execute(
            "INSERT INTO lots (product_id, lot, at, on_hand, blocked, unit_cost, order_id,"
            " produced) VALUES (?, ?, ?, ?, 1, ?, ?, ?)",
            (order["product_id"], f"OP-{order['id']}", at, good, str(unit_cost), order["id"], good),
        )


@router.post("/api/sessions/{id}/reverse", 200)
def reverse(req: Req) -> Any:
    db, session = req.db, _session_in_url(req)
    reason = as_text(req.body.get("reason"))
    order = get_existing_order(db, session["order_id"])
    if session["status"] != "finished" or order["status"] != "in_progress":
        raise conflict("INVALID_STATE")
    steps = order_steps(db, order)
    if session["seq"] < len(steps):
        step, following = steps[session["seq"] - 1], steps[session["seq"]]
        if following.has_open or step.good - session["good"] < following.processed:
            raise conflict("REVERSAL_BLOCKED")
    # A situação das etapas é derivada das sessões, então já sai recalculada. O
    # estorno nunca conclui a ordem: só reduz quantidades e não fecha sessões.
    db.execute(
        "UPDATE sessions SET status = 'reversed', reverse_reason = ? WHERE id = ?",
        (reason, session["id"]),
    )
    return _session_view(db, session["id"])
