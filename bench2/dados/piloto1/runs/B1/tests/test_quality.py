from typing import Any

from fastapi.testclient import TestClient

from tests.helpers import (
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


def _produce(client: TestClient, product: int, quantity: int, good: int | None = None) -> int:
    order = make_order(client, product, quantity)["id"]
    assert client.post(f"/api/orders/{order}/release").status_code == 200
    start = {"operator": f"op{order}", "at": "2026-01-05T08:00"}
    session = client.post(f"/api/orders/{order}/steps/1/start", json=start).json()
    good = quantity if good is None else good
    finish = {"at": "2026-01-05T09:00", "good": good, "scrap": quantity - good}
    response = client.post(f"/api/sessions/{session['id']}/finish", json=finish)
    assert response.status_code == 200, response.text
    return int(order)


def _inspect(client: TestClient, serial: str, result: str) -> Any:
    body = {"result": result, "inspector": " Ana ", "at": "2026-01-05T10:00"}
    return client.post(f"/api/serials/{serial}/inspections", json=body)


def _lot(client: TestClient, product: int) -> dict[str, Any]:
    lot: dict[str, Any] = client.get(f"/api/stock/{product}").json()["lots"][-1]
    return lot


def test_lot_serials_and_rejection_after_approval(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    receive(client, raw, 10)
    product = _product(client, [(raw, 1)])
    order = _produce(client, product, 3, good=2)
    lot = _lot(client, product)
    assert (lot["lot"], lot["on_hand"], lot["blocked"]) == (f"OP-{order}", 2, True)
    first, second = f"OP-{order}-0001", f"OP-{order}-0002"
    for serial in (f"OP-{order}-1", f"OP-0{order}-0001", f"OP-{order}-0003", f"OP-{order}-0000"):
        assert client.get(f"/api/serials/{serial}").status_code == 404
    assert client.get(f"/api/serials/{first}").json()["status"] == "pending"

    response = _inspect(client, first, "approved")
    assert response.status_code == 201
    assert response.json()["inspector"] == "Ana"
    _inspect(client, first, "approved")
    assert _lot(client, product)["blocked"] is True
    _inspect(client, second, "approved")
    assert _lot(client, product)["blocked"] is False
    _inspect(client, second, "rejected")
    assert _lot(client, product)["blocked"] is True
    data = client.get(f"/api/serials/{second}").json()
    assert data["status"] == "rejected"
    assert data["lot_id"] == lot["lot_id"]
    assert [item["result"] for item in data["inspections"]] == ["approved", "rejected"]
    _inspect(client, second, "approved")
    assert _lot(client, product)["blocked"] is False
    assert _inspect(client, second, "maybe").status_code == 422


def test_rejecting_reserved_lot_records_nothing(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    receive(client, raw, 10)
    part = _product(client, [(raw, 1)])
    order = _produce(client, part, 1)
    serial = f"OP-{order}-0001"
    _inspect(client, serial, "approved")
    parent = make_order(client, _product(client, [(part, 1)]))["id"]
    assert client.post(f"/api/orders/{parent}/release").status_code == 200
    response = _inspect(client, serial, "rejected")
    assert (response.status_code, response.json()) == (409, {"error": "LOT_RESERVED"})
    data = client.get(f"/api/serials/{serial}").json()
    assert (data["status"], len(data["inspections"])) == ("approved", 1)


def test_trace_and_where_used_three_levels(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    bought = receive(client, raw, 100, lot="R1")
    part = _product(client, [(raw, 2)])
    part_order = _produce(client, part, 3)
    for piece in (1, 2, 3):
        _inspect(client, f"OP-{part_order}-{piece:04d}", "approved")
    middle = _product(client, [(part, 1)])
    middle_order = _produce(client, middle, 2)
    for piece in (1, 2):
        _inspect(client, f"OP-{middle_order}-{piece:04d}", "approved")
    top = _product(client, [(middle, 1), (part, 1), (raw, 1)])
    top_order = _produce(client, top, 1)

    part_lot, middle_lot = _lot(client, part)["lot_id"], _lot(client, middle)["lot_id"]
    leaf = {"product_id": raw, "lot_id": bought["lot_id"], "lot": "R1", "order_id": None}
    part_node = {
        "product_id": part,
        "lot_id": part_lot,
        "lot": f"OP-{part_order}",
        "order_id": part_order,
        "materials": [{**leaf, "quantity": 6, "materials": []}],
    }
    serial = f"OP-{top_order}-0001"
    assert client.get(f"/api/trace/{serial}").json() == {
        "serial": serial,
        "order_id": top_order,
        "materials": [
            {**leaf, "quantity": 1, "materials": []},
            {**part_node, "quantity": 1},
            {
                "product_id": middle,
                "lot_id": middle_lot,
                "lot": f"OP-{middle_order}",
                "quantity": 1,
                "order_id": middle_order,
                "materials": [{**part_node, "quantity": 2}],
            },
        ],
    }
    used = client.get(f"/api/lots/{bought['lot_id']}/where-used").json()
    assert used["serials"] == [
        *(f"OP-{part_order}-{n:04d}" for n in (1, 2, 3)),
        *(f"OP-{middle_order}-{n:04d}" for n in (1, 2)),
        serial,
    ]
    assert client.get(f"/api/lots/{middle_lot}/where-used").json() == {"serials": [serial]}
    assert client.get("/api/lots/999/where-used").status_code == 404
