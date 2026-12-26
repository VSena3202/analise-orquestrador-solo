"""Apontamento."""

from concurrent.futures import ThreadPoolExecutor
from typing import Any

from fastapi.testclient import TestClient

from app.core.db import read_tx
from tests.helpers import (
    add_routing,
    make_machine,
    make_made,
    make_order,
    make_raw,
    receive,
)


def _setup(client: TestClient, quantity: int = 10, steps: int = 2) -> dict[str, Any]:
    raw = make_raw(client)["id"]
    product = make_made(client, components=[(raw, 1)])["id"]
    machines = [make_machine(client)["id"] for _ in range(steps)]
    add_routing(client, product, [(machine, 0, 1) for machine in machines])
    receive(client, raw, quantity)
    order = make_order(client, product, quantity=quantity)
    assert client.post(f"/api/orders/{order['id']}/release").status_code == 200
    return {"order": order["id"], "product": product, "raw": raw}


def _start(client: TestClient, order: int, seq: int, operator: str = "ana", **extra: Any) -> Any:
    body = {"operator": operator, "at": "2026-01-05T08:00", **extra}
    return client.post(f"/api/orders/{order}/steps/{seq}/start", json=body)


def _act(client: TestClient, session: int, action: str, **body: Any) -> Any:
    return client.post(f"/api/sessions/{session}/{action}", json=body)


def _finish(
    client: TestClient, session: int, good: int, scrap: int = 0, at: str = "2026-01-05T09:00"
) -> Any:
    return _act(client, session, "finish", at=at, good=good, scrap=scrap)


def _run(client: TestClient, order: int, seq: int, good: int, scrap: int = 0) -> int:
    started = _start(client, order, seq)
    assert started.status_code == 201, started.text
    session = int(started.json()["id"])
    finished = _finish(client, session, good, scrap)
    assert finished.status_code == 200, finished.text
    return session


def _order(client: TestClient, order: int) -> dict[str, Any]:
    data: dict[str, Any] = client.get(f"/api/orders/{order}").json()
    return data


def _statuses(client: TestClient, order: int) -> list[str]:
    return [step["status"] for step in _order(client, order)["steps"]]


def _lots(client: TestClient, product: int) -> list[dict[str, Any]]:
    data: list[dict[str, Any]] = client.get(f"/api/stock/{product}").json()["lots"]
    return data


def test_first_start_consumes_and_pauses_are_excluded(client: TestClient, db_path: str) -> None:
    ids = _setup(client)
    started = _start(client, ids["order"], 1, operator="  Ana ")
    assert started.status_code == 201
    session = started.json()
    assert session == {
        "id": 1,
        "order_id": ids["order"],
        "seq": 1,
        "operator": "Ana",
        "rework": False,
        "status": "running",
        "started_at": "2026-01-05T08:00",
        "finished_at": None,
        "worked_minutes": None,
        "good": None,
        "scrap": None,
    }
    assert _order(client, ids["order"])["status"] == "in_progress"
    assert _order(client, ids["order"])["reservations"] == []
    lot = _lots(client, ids["raw"])[0]
    assert (lot["on_hand"], lot["reserved"]) == (0, 0)
    assert client.post(f"/api/orders/{ids['order']}/cancel").status_code == 409

    early = "2026-01-05T07:59"
    assert _act(client, 1, "pause", at=early, reason="x").status_code == 422
    assert _act(client, 1, "resume", at="2026-01-05T08:10").status_code == 409
    assert _act(client, 1, "pause", at="2026-01-05T08:10", reason="x").status_code == 200
    assert _act(client, 1, "pause", at="2026-01-05T08:11", reason="x").status_code == 409
    assert _act(client, 1, "resume", at="2026-01-05T08:30").status_code == 200
    assert _act(client, 1, "pause", at="2026-01-05T08:45", reason="y").status_code == 200
    finished = _finish(client, 1, 1).json()
    assert (finished["status"], finished["worked_minutes"]) == ("finished", 25)
    assert _finish(client, 1, 0).status_code == 409
    assert _finish(client, 1, 0, at=early).status_code == 422
    with read_tx(db_path) as conn:
        segments = conn.execute('SELECT start, "end" FROM session_segments ORDER BY id').fetchall()
        kinds = [row[0] for row in conn.execute("SELECT kind FROM session_events ORDER BY id")]
    assert [(row[0][-5:], row[1][-5:]) for row in segments] == [
        ("08:00", "08:10"),
        ("08:30", "08:45"),
    ]
    assert kinds == ["start", "pause", "resume", "pause", "finish"]


def test_not_found_and_validation_precede_conflicts(client: TestClient) -> None:
    ids = _setup(client)
    assert _start(client, 999, 1).status_code == 404
    for seq in (0, 3):
        assert client.post(f"/api/orders/{ids['order']}/steps/{seq}/start").status_code == 404
    assert _start(client, ids["order"], 1, rework=None).status_code == 422
    assert _start(client, ids["order"], 1, operator=" ").status_code == 422
    assert _act(client, 999, "finish").status_code == 404
    session = _start(client, ids["order"], 1, rework=False).json()["id"]
    assert _finish(client, session, -1).status_code == 422
    assert _finish(client, session, 11).json() == {"error": "QUANTITY_EXCEEDED"}
    assert _finish(client, session, 2**62, 2**62).status_code == 409


def test_start_check_order(client: TestClient) -> None:
    ids = _setup(client)
    other = _setup(client)
    assert _start(client, ids["order"], 1).status_code == 201
    assert _start(client, ids["order"], 2, "ANA").json() == {"error": "OPERATOR_BUSY"}
    assert _start(client, ids["order"], 1, "bia").json() == {"error": "MACHINE_BUSY"}
    assert _start(client, ids["order"], 2, "bia").json() == {"error": "STEP_NOT_READY"}
    assert _start(client, other["order"], 1, "bia", rework=True).json() == {
        "error": "STEP_NOT_READY"
    }


def test_done_chain_lot_and_invalid_state(client: TestClient) -> None:
    ids = _setup(client)
    order = ids["order"]
    _run(client, order, 1, good=4)
    _run(client, order, 2, good=4)
    # Etapa 2 alcançou o que a 1 entregou, mas a 1 não terminou.
    assert _statuses(client, order) == ["in_progress", "in_progress"]
    assert _start(client, order, 2).json() == {"error": "STEP_NOT_READY"}
    _run(client, order, 1, good=5, scrap=1)
    assert _statuses(client, order) == ["done", "in_progress"]
    assert _start(client, order, 1).json() == {"error": "INVALID_STATE"}
    _run(client, order, 2, good=3, scrap=2)
    data = _order(client, order)
    assert (data["status"], data["good"], data["scrap"]) == ("done", 7, 3)
    assert _start(client, order, 1, rework=True).json() == {"error": "INVALID_STATE"}
    assert _act(client, 1, "reverse", reason="x").json() == {"error": "INVALID_STATE"}
    lot = _lots(client, ids["product"])[0]
    assert (lot["lot"], lot["on_hand"], lot["blocked"]) == (f"OP-{order}", 7, True)


def test_rework_holds_order_open(client: TestClient) -> None:
    ids = _setup(client, steps=1)
    order = ids["order"]
    _run(client, order, 1, good=1)
    rework = _start(client, order, 1, "bia", rework=True).json()["id"]
    assert _finish(client, rework, 1).status_code == 422
    assert _finish(client, rework, 0).status_code == 200
    add = _setup(client, quantity=2)
    _run(client, add["order"], 1, good=2)
    held = _start(client, add["order"], 1, "bia", rework=True).json()["id"]
    _run(client, add["order"], 2, good=2)
    assert _statuses(client, add["order"]) == ["done", "done"]
    assert _order(client, add["order"])["status"] == "in_progress"
    assert _lots(client, add["product"]) == []
    assert _finish(client, held, 0, at="2026-01-06T10:00").status_code == 200
    assert _order(client, add["order"])["status"] == "done"
    assert len(_lots(client, add["product"])) == 1


def test_upstream_good_zero_finishes_order_without_lot(client: TestClient) -> None:
    ids = _setup(client)
    _run(client, ids["order"], 1, good=0, scrap=10)
    data = _order(client, ids["order"])
    assert data["status"] == "done"
    assert [step["status"] for step in data["steps"]] == ["done", "done"]
    assert _lots(client, ids["product"]) == []


def test_reverse_blocked_then_refinish(client: TestClient) -> None:
    ids = _setup(client)
    order = ids["order"]
    first = _run(client, order, 1, good=10)
    second = int(_start(client, order, 2).json()["id"])
    assert _act(client, second, "reverse", reason="x").json() == {"error": "INVALID_STATE"}
    assert _act(client, first, "reverse", reason="x").json() == {"error": "REVERSAL_BLOCKED"}
    assert _finish(client, second, 4).status_code == 200
    assert _act(client, first, "reverse", reason="x").json() == {"error": "REVERSAL_BLOCKED"}
    assert _act(client, second, "reverse", reason=" ").status_code == 422
    reversed_session = _act(client, second, "reverse", reason="erro").json()
    assert (reversed_session["status"], reversed_session["good"]) == ("reversed", 4)
    assert _statuses(client, order) == ["done", "pending"]
    assert _act(client, first, "reverse", reason="erro").status_code == 200
    assert _statuses(client, order) == ["pending", "pending"]
    assert _order(client, order)["status"] == "in_progress"
    assert _lots(client, ids["raw"])[0]["on_hand"] == 0
    _run(client, order, 1, good=10)
    _run(client, order, 2, good=10)
    assert _order(client, order)["status"] == "done"
    assert _lots(client, ids["product"])[0]["on_hand"] == 10


def test_simultaneous_starts(client: TestClient) -> None:
    ids = _setup(client, steps=1)
    with ThreadPoolExecutor(8) as pool:
        responses = list(pool.map(lambda i: _start(client, ids["order"], 1, f"op{i}"), range(8)))
    assert sorted(r.status_code for r in responses) == [201] + [409] * 7
    assert {r.json().get("error") for r in responses} == {None, "MACHINE_BUSY"}
    assert _lots(client, ids["raw"])[0]["on_hand"] == 0
