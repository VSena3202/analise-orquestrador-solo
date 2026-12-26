from concurrent.futures import ThreadPoolExecutor
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.core.db import write_tx
from tests.helpers import make_made, make_raw, receive


def check(response: Any, status: int, code: str) -> None:
    assert (response.status_code, response.json()) == (status, {"error": code})


def adjust(client: TestClient, lot_id: int, delta: int) -> Any:
    body = {"lot_id": lot_id, "delta": delta, "reason": "r"}
    return client.post("/api/stock/adjustments", json=body)


def reserve(db_path: str, lot_id: int, quantity: int) -> None:
    with write_tx(db_path) as conn:
        conn.execute("UPDATE lots SET reserved = ? WHERE id = ?", (quantity, lot_id))


def receipt(product_id: int, **change: Any) -> dict[str, Any]:
    body = {"product_id": product_id, "lot": "A", "quantity": 1, "at": "2026-01-01T00:00"}
    return body | change


def test_receipts(client: TestClient) -> None:
    raw = make_raw(client, cost=7)["id"]
    lot = receive(client, raw, 3, lot=" A ")
    assert lot == {"lot_id": 1, "product_id": raw, "lot": "A", "on_hand": 3, "reserved": 0,
                   "blocked": False, "unit_cost": 7}
    assert receive(client, raw, 1, lot="a", cost=0)["unit_cost"] == 0
    check(client.post("/api/stock/receipts", json=receipt(raw)), 409, "DUPLICATE_LOT")
    other = make_raw(client)["id"]
    assert client.post("/api/stock/receipts", json=receipt(other)).status_code == 201


@pytest.mark.parametrize(
    "change",
    [{"unit_cost": None}, {"unit_cost": -1}, {"quantity": 0}, {"quantity": "1"},
     {"at": "2026-02-30T00:00"}, {"lot": " "}, {"product_id": 99}],
)
def test_invalid_receipt(client: TestClient, change: dict[str, Any]) -> None:
    raw = make_raw(client)["id"]
    receive(client, raw, 1, lot="A")
    check(client.post("/api/stock/receipts", json=receipt(raw) | change), 422, "INVALID")


def test_receipt_of_made_is_invalid(client: TestClient) -> None:
    made = make_made(client)["id"]
    check(client.post("/api/stock/receipts", json=receipt(made)), 422, "INVALID")


def test_stock_query_is_fifo_and_skips_blocked(client: TestClient, db_path: str) -> None:
    raw = make_raw(client)["id"]
    late = receive(client, raw, 5, at="2026-02-01T00:00")["lot_id"]
    early = receive(client, raw, 4, at="2026-01-01T00:00")["lot_id"]
    tie = receive(client, raw, 2, at="2026-01-01T00:00")["lot_id"]
    reserve(db_path, early, 1)
    assert client.post(f"/api/lots/{late}/block").json()["blocked"] is True
    assert adjust(client, tie, -2).json()["on_hand"] == 0
    stock = client.get(f"/api/stock/{raw}").json()
    assert [lot["lot_id"] for lot in stock["lots"]] == [early, tie, late]
    assert (stock["on_hand"], stock["reserved"], stock["available"]) == (9, 1, 3)
    check(client.get("/api/stock/99"), 404, "NOT_FOUND")


def test_adjustments(client: TestClient, db_path: str) -> None:
    raw = make_raw(client)["id"]
    lot = receive(client, raw, 5)["lot_id"]
    reserve(db_path, lot, 3)
    check(adjust(client, lot, -3), 409, "INSUFFICIENT_STOCK")
    assert adjust(client, lot, -2).status_code == 201
    for lot_id, delta in [(lot, 0), (99, -1), (lot, 2**63 - 1)]:
        check(adjust(client, lot_id, delta), 422, "INVALID")
    body = {"lot_id": lot, "delta": -100, "reason": " "}
    check(client.post("/api/stock/adjustments", json=body), 422, "INVALID")


def test_block_and_unblock(client: TestClient, db_path: str) -> None:
    lot = receive(client, make_raw(client)["id"], 5)["lot_id"]
    reserve(db_path, lot, 1)
    check(client.post(f"/api/lots/{lot}/block"), 409, "LOT_RESERVED")
    assert client.post(f"/api/lots/{lot}/unblock").status_code == 200
    reserve(db_path, lot, 0)
    for action, blocked in [("block", True), ("block", True), ("unblock", False)]:
        response = client.post(f"/api/lots/{lot}/{action}", content=b"{")
        assert (response.status_code, response.json()["blocked"]) == (200, blocked)
    for action in ("block", "unblock"):
        check(client.post(f"/api/lots/99/{action}"), 404, "NOT_FOUND")


def test_unblock_produced_lot_needs_all_serials_approved(
    client: TestClient, db_path: str
) -> None:
    made = make_made(client, components=[(make_raw(client)["id"], 1)])["id"]
    with write_tx(db_path) as conn:
        for statement in (
            "INSERT INTO machines VALUES (1, 'm', 0)",
            f"INSERT INTO routing_versions VALUES ({made}, 1)",
            f"INSERT INTO routing_steps VALUES ({made}, 1, 1, 1, 0, 1), ({made}, 1, 2, 1, 0, 1)",
            f"INSERT INTO orders VALUES (1, {made}, 3, '2026-01-01T00:00', 1, 'done', 1, 1)",
            f"INSERT INTO lots VALUES (1, {made}, 'OP-1', '2026-01-01T00:00', 2, 0, 1, 0, 1)",
            "INSERT INTO sessions (order_id, seq, machine_id, operator, operator_key, rework,"
            " status, started_at, last_event_at, finished_at, worked_minutes, good, scrap)"
            " SELECT 1, column1, 1, 'o', 'o', 0, column2, 'a', 'a', 'a', 1, column3, 0"
            " FROM (VALUES (1, 'finished', 3), (2, 'finished', 1), (2, 'finished', 1),"
            " (2, 'reversed', 1))",
            "INSERT INTO serial_status VALUES (1, 1, 'approved'), (1, 2, 'rejected')",
        ):
            conn.execute(statement)
    check(client.post("/api/lots/1/unblock"), 409, "QUALITY_PENDING")
    with write_tx(db_path) as conn:
        conn.execute("UPDATE serial_status SET status = 'approved'")
    assert client.post("/api/lots/1/unblock").json()["blocked"] is False
    with write_tx(db_path) as conn:
        conn.execute("DELETE FROM serial_status")
    assert client.post("/api/lots/1/unblock").status_code == 200


def test_concurrent_adjustments_never_go_below_reserved(
    client: TestClient, db_path: str
) -> None:
    raw = make_raw(client)["id"]
    lot = receive(client, raw, 12)["lot_id"]
    reserve(db_path, lot, 2)
    with ThreadPoolExecutor(max_workers=16) as pool:
        codes = list(pool.map(lambda _: adjust(client, lot, -1).status_code, range(30)))
    assert (codes.count(201), codes.count(409)) == (10, 20)
    assert client.get(f"/api/stock/{raw}").json()["on_hand"] == 2


def test_concurrent_receipts(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    with ThreadPoolExecutor(max_workers=16) as pool:
        same = list(pool.map(
            lambda _: client.post("/api/stock/receipts", json=receipt(raw)).status_code,
            range(20),
        ))
        keyed = list(pool.map(
            lambda _: client.post("/api/stock/receipts", json=receipt(raw, lot="B"),
                                  headers={"Idempotency-Key": "k"}).status_code,
            range(20),
        ))
    assert (same.count(201), same.count(409)) == (1, 19)
    assert keyed == [201] * 20
    assert client.get(f"/api/stock/{raw}").json()["on_hand"] == 2
