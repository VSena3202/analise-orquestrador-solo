"""Ordens de produção."""

from concurrent.futures import ThreadPoolExecutor
from typing import Any

from fastapi.testclient import TestClient

from tests.helpers import (
    add_bom,
    add_routing,
    make_machine,
    make_made,
    make_order,
    make_raw,
    receive,
)


def _product(client: TestClient, components: list[tuple[int, int]]) -> int:
    product = make_made(client, components=components)["id"]
    add_routing(client, product, [(make_machine(client)["id"], 0, 1)])
    return int(product)


def _order_body(product_id: int, **changes: Any) -> dict[str, Any]:
    body = {"product_id": product_id, "quantity": 1, "due": "2026-12-31T17:00", "priority": 1}
    return {**body, **changes}


def _stock(client: TestClient, product_id: int) -> dict[str, Any]:
    data: dict[str, Any] = client.get(f"/api/stock/{product_id}").json()
    return data


def test_create_validation_and_missing_structures(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    made = make_made(client)["id"]
    bad = [
        _order_body(999),
        _order_body(raw),
        _order_body(made, quantity=0),
        _order_body(made, priority=6),
        _order_body(made, due="2026-02-30T10:00"),
    ]
    for body in bad:
        assert client.post("/api/orders", json=body).status_code == 422
    response = client.post("/api/orders", json=_order_body(made))
    assert response.json() == {"error": "BOM_MISSING"}
    add_bom(client, made, [(raw, 1)])
    response = client.post("/api/orders", json=_order_body(made))
    assert (response.status_code, response.json()) == (409, {"error": "ROUTING_MISSING"})
    assert client.get("/api/orders").json() == []
    assert client.get("/api/orders/1").status_code == 404
    assert client.get("/api/orders/abc").status_code == 404


def test_versions_are_frozen(client: TestClient) -> None:
    first, second = make_raw(client)["id"], make_raw(client)["id"]
    product = _product(client, [(first, 2)])
    receive(client, first, 10)
    receive(client, second, 10)
    order = make_order(client, product, quantity=3)
    assert order["status"] == "draft"
    assert order["steps"][0]["status"] == "pending"
    add_bom(client, product, [(second, 5)])
    add_routing(client, product, [(make_machine(client)["id"], 9, 9)] * 2)
    released = client.post(f"/api/orders/{order['id']}/release").json()
    assert (released["bom_version"], released["routing_version"]) == (1, 1)
    assert len(released["steps"]) == 1
    assert [(r["product_id"], r["quantity"]) for r in released["reservations"]] == [(first, 6)]
    newer = make_order(client, product)
    assert (newer["bom_version"], newer["routing_version"]) == (2, 2)
    assert client.get("/api/orders").json() == [released, newer]


def test_release_fifo_skips_blocked_and_is_all_or_nothing(client: TestClient) -> None:
    first, second = make_raw(client)["id"], make_raw(client)["id"]
    product = _product(client, [(second, 1), (first, 1)])
    late = receive(client, first, 5, at="2026-01-03T08:00")["lot_id"]
    early = receive(client, first, 2, at="2026-01-02T08:00")["lot_id"]
    blocked = receive(client, first, 50, at="2026-01-01T08:00")["lot_id"]
    assert client.post(f"/api/lots/{blocked}/block").status_code == 200
    order = make_order(client, product, quantity=4)
    url = f"/api/orders/{order['id']}/release"
    response = client.post(url)
    assert (response.status_code, response.json()) == (409, {"error": "INSUFFICIENT_STOCK"})
    assert _stock(client, first)["reserved"] == 0
    other = receive(client, second, 4)["lot_id"]
    reservations = client.post(url).json()["reservations"]
    assert [(r["lot_id"], r["quantity"]) for r in reservations] == [
        (early, 2),
        (late, 2),
        (other, 4),
    ]
    assert client.post(url).json() == {"error": "INVALID_STATE"}
    cancelled = client.post(f"/api/orders/{order['id']}/cancel").json()
    assert (cancelled["status"], cancelled["reservations"]) == ("cancelled", [])
    assert _stock(client, first)["reserved"] == _stock(client, second)["reserved"] == 0
    for action in ("release", "cancel"):
        assert client.post(f"/api/orders/{order['id']}/{action}").status_code == 409
        assert client.post(f"/api/orders/999/{action}").status_code == 404


def test_simultaneous_releases_compete_for_lot(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    product = _product(client, [(raw, 1)])
    receive(client, raw, 5)
    ids = [make_order(client, product, quantity=2)["id"] for _ in range(8)]
    with ThreadPoolExecutor(8) as pool:
        codes = list(pool.map(lambda i: client.post(f"/api/orders/{i}/release").status_code, ids))
    assert sorted(codes) == [200] * 2 + [409] * 6
    assert _stock(client, raw)["reserved"] == 4


def test_huge_quantities_do_not_overflow(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    product = _product(client, [(raw, 2**62)])
    receive(client, raw, 1)
    order = make_order(client, product, quantity=2**62)
    assert client.post(f"/api/orders/{order['id']}/release").status_code == 409
