from typing import Any

import pytest
from conftest import Api


def test_receipts_and_fifo(api: Api) -> None:
    raw = api.raw(50)
    late = api.receive(raw, 5, "2024-01-03T00:00", unit_cost=0)
    early = api.receive(raw, 7, "2024-01-01T00:00")
    assert (late["unit_cost"], early["unit_cost"]) == (0, 50)
    api.post(f"/lots/{early['lot_id']}/block", status=200)
    early["blocked"] = True
    assert api.get(f"/stock/{raw}") == {
        "product_id": raw,
        "on_hand": 12,
        "reserved": 0,
        "available": 5,
        "lots": [early, late],
    }
    api.get("/stock/99", 404)


@pytest.mark.parametrize(
    "change",
    [
        {"product_id": 99},
        {"product_id": "1"},
        {"lot": ""},
        {"quantity": 0},
        {"unit_cost": -1},
        {"at": "2024-02-30T00:00"},
        {"at": "2024-01-01T24:00"},
        {"at": "2024-01-01 00:00"},
        {"at": "2024-01-01T00:00Z"},
    ],
)
def test_invalid_receipts(api: Api, change: dict[str, Any]) -> None:
    valid = {"product_id": api.raw(), "lot": "A", "quantity": 1, "at": "2024-01-01T00:00"}
    api.fails("/stock/receipts", {**valid, **change}, 422, "INVALID")
    api.post("/stock/receipts", valid)
    api.fails("/stock/receipts", valid, 409, "DUPLICATE_LOT")
    api.fails("/stock/receipts", {**valid, "product_id": api.made()}, 422, "INVALID")


def test_adjustments_and_reserved_lots(api: Api) -> None:
    raw = api.raw()
    lot = api.receive(raw, 10)["lot_id"]
    api.order(api.made({raw: 4}, [(api.machine(), 0, 1)]), 1)
    body = {"lot_id": lot, "delta": -6, "reason": "perda"}
    for change in ({"delta": 0}, {"reason": " "}, {"lot_id": 99}, {"delta": True}):
        api.fails("/stock/adjustments", {**body, **change}, 422, "INVALID")
    api.fails("/stock/adjustments", {**body, "delta": -7}, 409, "INSUFFICIENT_STOCK")
    result = api.post("/stock/adjustments", body)
    assert (result["on_hand"], result["reserved"]) == (4, 4)
    api.fails(f"/lots/{lot}/block", None, 409, "LOT_RESERVED")


def test_block_is_repeatable(api: Api) -> None:
    lot = api.receive(api.raw(), 1)["lot_id"]
    for action, blocked in (("block", True), ("unblock", False)):
        for _ in range(2):
            assert api.post(f"/lots/{lot}/{action}", status=200)["blocked"] is blocked
    api.fails("/lots/99/block", None, 404, "NOT_FOUND")
