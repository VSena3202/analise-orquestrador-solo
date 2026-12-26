from typing import Any

import pytest
from conftest import Api


@pytest.mark.parametrize(
    "change",
    [
        {"sku": "  "},
        {"sku": 1},
        {"sku": "\ud800"},
        {"name": None},
        {"type": "x"},
        {"type": []},
        {"unit_cost": -1},
        {"unit_cost": True},
        {"unit_cost": 1.0},
        {"unit_cost": "1"},
        {"unit_cost": None},
        {"unit_cost": 2**63},
        {"type": "made"},
    ],
)
def test_invalid_product(api: Api, change: dict[str, Any]) -> None:
    import json

    body = {"sku": "A", "name": "N", "type": "raw", "unit_cost": 1, **change}
    response = api.client.post("/api/products", content=json.dumps(body))
    assert (response.status_code, response.json()) == (422, {"error": "INVALID"})


def test_products(api: Api) -> None:
    created = api.post("/products", {"sku": " Aço ", "name": " B ", "type": "made"})
    assert created == {"id": 1, "sku": "Aço", "name": "B", "type": "made", "unit_cost": None}
    api.fail("/products", {"sku": "AÇO", "name": "B", "type": "made"}, 409, "DUPLICATE_SKU")
    assert api.get("/products/1") == created
    assert api.get("/products") == [created]


def test_bom_versions_and_cycle(api: Api) -> None:
    raw, a, b = api.raw(), api.product(), api.product()
    api.get(f"/products/{a}/bom", 404)
    first = api.post(f"/products/{a}/bom", {"items": [{"component_id": b, "quantity": 2}]})
    assert first == {"version": 1, "items": [{"component_id": b, "quantity": 2}]}
    to_a = {"items": [{"component_id": a, "quantity": 1}]}
    api.fail(f"/products/{b}/bom", to_a, 409, "BOM_CYCLE")
    api.fail(f"/products/{a}/bom", to_a, 409, "BOM_CYCLE")
    to_raw = {"items": [{"component_id": raw, "quantity": 1}]}
    assert api.post(f"/products/{a}/bom", to_raw)["version"] == 2
    api.post(f"/products/{b}/bom", to_a)  # só a versão mais recente conta
    assert api.get(f"/products/{a}/bom")["version"] == 2
    assert api.get(f"/products/{a}/bom?version=1") == first
    api.get(f"/products/{a}/bom?version=3", 404)
    api.get(f"/products/{a}/bom?version=0", 404)
    api.get(f"/products/{a}/bom?version=x", 422)
    item = to_raw["items"][0]
    for items in ([], None, [1], [item, item], [{"component_id": 99, "quantity": 1}]):
        api.fail(f"/products/{a}/bom", {"items": items}, 422, "INVALID")
    api.fail(f"/products/{raw}/bom", to_a, 422, "INVALID")


def test_explosion(api: Api) -> None:
    r1, r2, machine = api.raw(), api.raw(), api.machine()
    sub = api.made({r2: 3, r1: 1}, [machine])
    mid = api.made({sub: 2, r1: 1}, [machine])
    top = api.made({mid: 1, sub: 1}, [machine])
    assert api.get(f"/products/{top}/explosion?quantity=10") == {
        "materials": [{"product_id": r1, "quantity": 40}, {"product_id": r2, "quantity": 90}]
    }
    assert api.get(f"/products/{r1}/explosion?quantity=7") == {
        "materials": [{"product_id": r1, "quantity": 7}]
    }
    for query in ("", "?quantity=0", "?quantity=1.5", "?quantity=x"):
        api.get(f"/products/{top}/explosion{query}", 422)
    broken = api.made({api.product(): 1}, [machine])
    assert api.get(f"/products/{broken}/explosion?quantity=1", 409) == {"error": "BOM_MISSING"}


def test_explosion_of_deep_shared_structure(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    left = right = raw
    for _ in range(40):
        left, right = (api.made({n: 1 for n in {left, right}}, [machine]) for _ in range(2))
    result = api.get(f"/products/{left}/explosion?quantity=1")
    assert result["materials"] == [{"product_id": raw, "quantity": 2**39}]


def test_receipts_and_fifo(api: Api) -> None:
    raw = api.raw(unit_cost=70)
    late = api.receive(raw, "B", 5, "2025-02-01T00:00")
    early = api.receive(raw, " A ", 3, "2025-01-01T00:00")
    body = {"product_id": raw, "lot": "A", "quantity": 1, "at": "2025-01-01T00:00"}
    api.fail("/stock/receipts", body, 409, "DUPLICATE_LOT")
    assert api.post("/stock/receipts", {**body, "lot": "C", "unit_cost": 0})["unit_cost"] == 0
    stock = api.get(f"/stock/{raw}")
    assert [lot["lot_id"] for lot in stock["lots"]][-1] == late
    assert stock["lots"][0] == {
        "lot_id": early, "product_id": raw, "lot": "A", "on_hand": 3, "reserved": 0,
        "blocked": False, "unit_cost": 70,
    }  # fmt: skip
    for change in (
        {"product_id": api.product()},
        {"product_id": 999},
        {"quantity": 0},
        {"unit_cost": -1},
        {"at": "2025-02-30T00:00"},
        {"at": "2025-01-01T00:00:00"},
        {"at": "2025-01-01 00:00"},
        {"at": 5},
    ):
        api.fail("/stock/receipts", {**body, "lot": "D", **change}, 422, "INVALID")
    api.get("/stock/999", 404)


def test_adjust_and_block(api: Api) -> None:
    raw = api.raw(10)
    lot = api.get(f"/stock/{raw}")["lots"][0]["lot_id"]
    api.released(api.made({raw: 1}, [api.machine()]), 4)
    api.fail(f"/lots/{lot}/block", None, 409, "LOT_RESERVED")
    adjust = {"lot_id": lot, "delta": -7, "reason": "perda"}
    api.fail("/stock/adjustments", adjust, 409, "INSUFFICIENT_STOCK")
    assert api.post("/stock/adjustments", {**adjust, "delta": -6})["on_hand"] == 4
    for change in ({"delta": 0}, {"lot_id": 99}, {"reason": " "}, {"delta": 2**63 - 1}):
        api.fail("/stock/adjustments", {**adjust, **change}, 422, "INVALID")
    free = api.receive(raw, "L2", 5)
    for _ in range(2):
        assert api.post(f"/lots/{free}/block", None, 200)["blocked"] is True
    assert api.get(f"/stock/{raw}")["available"] == 0
    for _ in range(2):
        assert api.post(f"/lots/{free}/unblock", None, 200)["blocked"] is False
    assert api.get(f"/stock/{raw}")["available"] == 5
