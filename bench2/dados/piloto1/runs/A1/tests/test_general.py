from concurrent.futures import ThreadPoolExecutor
from typing import Any

import pytest
from conftest import Api
from fastapi.testclient import TestClient

from app.main import create_app

PRODUCT = {"sku": "A", "name": "a", "type": "raw", "unit_cost": 1}


def send(api: Api, path: str, body: Any, key: str) -> Any:
    return api.client.post("/api" + path, json=body, headers={"Idempotency-Key": key})


def test_unknown_routes_use_error_format(api: Api) -> None:
    assert api.get("/nada", 404) == {"error": "NOT_FOUND"}
    assert api.client.delete("/api/products").json() == {"error": "METHOD_NOT_ALLOWED"}


@pytest.mark.parametrize(
    "body", [b"", b"{", b"[]", b'{"sku": NaN}', b"\xff", b"[" * 200_000, b'{"sku":"\\ud800"}']
)
def test_malformed_bodies(api: Api, body: bytes) -> None:
    response = api.client.post("/api/products", content=body)
    assert (response.status_code, response.json()) == (422, {"error": "INVALID"})


def test_url_is_checked_before_body(api: Api) -> None:
    for path in ("/products/9/bom", "/sessions/x/pause", "/orders/99999999999999999999/release"):
        api.fails(path, [], 404, "NOT_FOUND")


def test_integers_beyond_sqlite_are_invalid(api: Api) -> None:
    api.fails("/products", {**PRODUCT, "unit_cost": 2**63}, 422, "INVALID")
    lot = api.receive(api.raw(), 2**63 - 1)
    body = {"lot_id": lot["lot_id"], "delta": 1, "reason": "x"}
    api.fails("/stock/adjustments", body, 422, "INVALID")


def test_idempotency_replays_and_survives_restart(api: Api, db_path: str) -> None:
    first = send(api, "/products", PRODUCT, "k")
    again = send(api, "/products", dict(reversed(PRODUCT.items())), "k")
    assert first.status_code == again.status_code == 201
    assert first.content == again.content
    with TestClient(create_app(db_path)) as client:
        restarted = Api(client)
        assert send(restarted, "/products", PRODUCT, "k").content == first.content
        assert len(restarted.get("/products")) == 1


def test_idempotency_conflicts(api: Api) -> None:
    send(api, "/products", PRODUCT, "k")
    for path, body in (("/products", {**PRODUCT, "sku": "B"}), ("/machines", PRODUCT)):
        response = send(api, path, body, "k")
        assert response.status_code == 409
        assert response.json() == {"error": "IDEMPOTENCY_CONFLICT"}


def test_failures_are_not_memorized(api: Api) -> None:
    assert send(api, "/products", {}, "k").status_code == 422
    assert send(api, "/products", PRODUCT, "k").status_code == 201


def test_simultaneous_requests(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    product = api.made({raw: 1}, [(machine, 0, 1)])
    api.receive(raw, 5)
    orders = [api.order(product, 1, release=False) for _ in range(12)]
    with ThreadPoolExecutor(12) as pool:
        codes = list(
            pool.map(lambda o: api.client.post(f"/api/orders/{o}/release").status_code, orders)
        )
        replies = list(pool.map(lambda _: send(api, "/products", PRODUCT, "k").content, orders))
    assert sorted(codes) == [200] * 5 + [409] * 7
    assert len(set(replies)) == 1
    assert api.get(f"/stock/{raw}")["reserved"] == 5


def test_unexpected_failure_changes_nothing(db_path: str, monkeypatch: pytest.MonkeyPatch) -> None:
    app = create_app(db_path)
    with TestClient(app, raise_server_exceptions=False) as client:
        api = Api(client)
        with monkeypatch.context() as patch:
            patch.setattr("app.core.body_hash", lambda body: 1 / 0)
            response = send(api, "/products", PRODUCT, "k")
        assert (response.status_code, response.json()) == (500, {"error": "INTERNAL"})
        assert api.get("/products") == []
        assert send(api, "/products", PRODUCT, "k").status_code == 201
