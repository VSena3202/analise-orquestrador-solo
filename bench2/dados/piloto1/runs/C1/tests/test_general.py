import json
from concurrent.futures import ThreadPoolExecutor

import pytest
from conftest import Api
from fastapi.testclient import TestClient

from app.main import create_app

PRODUCT = {"sku": "X", "name": "Aço", "type": "raw", "unit_cost": 5}


def test_unknown_routes_use_error_format(api: Api) -> None:
    assert api.get("/nada", 404) == {"error": "NOT_FOUND"}
    assert api.client.delete("/api/products").json() == {"error": "METHOD_NOT_ALLOWED"}
    for bad in ("abc", "0", "01", "9" * 30):
        assert api.get(f"/products/{bad}", 404) == {"error": "NOT_FOUND"}


@pytest.mark.parametrize(
    "raw", [b"", b"{", b"[]", b"null", b"\xff", b'{"sku": NaN}', b"[" * 100_000]
)
def test_malformed_body(api: Api, raw: bytes) -> None:
    response = api.client.post("/api/products", content=raw)
    assert (response.status_code, response.json()) == (422, {"error": "INVALID"})


def test_url_is_checked_before_body(api: Api) -> None:
    api.fail("/products/99/bom", [], 404, "NOT_FOUND")
    api.fail("/orders/99/steps/1/start", {}, 404, "NOT_FOUND")
    api.fail("/sessions/99/finish", {}, 404, "NOT_FOUND")


def test_idempotent_replay_and_conflict(api: Api) -> None:
    first = api.post("/products", PRODUCT, key="k")
    assert api.post("/products", PRODUCT, key="k") == first
    reordered = json.dumps(dict(reversed(PRODUCT.items())), indent=2)
    response = api.client.post(
        "/api/products", content=reordered, headers={"Idempotency-Key": "k"}
    )
    assert response.json() == first
    conflict = {"error": "IDEMPOTENCY_CONFLICT"}
    assert api.post("/products", {**PRODUCT, "sku": "Y"}, 409, "k") == conflict
    machine = {"name": "M", "hourly_rate": 1, "shifts": []}
    assert api.post("/machines", machine, 409, "k") == conflict
    assert api.post("/products", {}, 422, "k") == {"error": "INVALID"}
    assert api.post("/lots/9/block", None, 404, "k") == {"error": "NOT_FOUND"}
    assert len(api.get("/products")) == 1


def test_errors_are_not_memorized(api: Api) -> None:
    api.post("/products", {}, 422, "k")
    api.post("/products", PRODUCT, 201, "k")


def test_replay_wins_over_current_state(api: Api) -> None:
    order = api.order(api.made({api.raw(10): 1}, [api.machine()]), 2)
    first = api.post(f"/orders/{order}/release", None, 200, "r")
    assert api.post(f"/orders/{order}/release", None, 200, "r") == first
    api.fail(f"/orders/{order}/release", None, 409, "INVALID_STATE")


def test_data_and_keys_survive_restart(db_path: str) -> None:
    with TestClient(create_app(db_path)) as client:
        first = Api(client).post("/products", PRODUCT, key="k")
    with TestClient(create_app(db_path)) as client:
        assert Api(client).post("/products", PRODUCT, key="k") == first
        assert Api(client).get("/products") == [first]


def test_concurrent_requests(api: Api) -> None:
    raw = api.raw(10)
    product = api.made({raw: 3}, [api.machine()])
    orders = [api.order(product, 1) for _ in range(8)]
    receipt = {"product_id": raw, "lot": "Z", "quantity": 1, "at": "2026-01-01T00:00"}

    def release(order: int) -> int:
        return api.client.post(f"/api/orders/{order}/release").status_code

    def receive(_: int) -> str:
        headers = {"Idempotency-Key": "same"}
        return api.client.post("/api/stock/receipts", json=receipt, headers=headers).text

    with ThreadPoolExecutor(8) as pool:
        statuses = sorted(pool.map(release, orders))
        bodies = set(pool.map(receive, range(8)))
    assert statuses == [200] * 3 + [409] * 5
    assert len(bodies) == 1
    stock = api.get(f"/stock/{raw}")
    assert (stock["on_hand"], stock["reserved"], stock["available"]) == (11, 9, 2)
