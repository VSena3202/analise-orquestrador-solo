from typing import Any

from fastapi.testclient import TestClient

from tests.helpers import add_routing, make_machine, make_made, make_order, make_raw, receive


def _released(client: TestClient, quantity: int, rate: int, unit_cost: int) -> int:
    raw = make_raw(client, cost=unit_cost)["id"]
    receive(client, raw, 100)
    product = make_made(client, components=[(raw, 1)])["id"]
    add_routing(client, product, [(make_machine(client, rate=rate)["id"], 0, 1)])
    order = make_order(client, product, quantity)["id"]
    assert client.post(f"/api/orders/{order}/release").status_code == 200
    return int(order)


def _run(
    client: TestClient,
    order: int,
    times: tuple[str, str],
    good: int,
    scrap: int = 0,
    rework: bool = False,
) -> dict[str, Any]:
    start = {"operator": "ana", "at": f"2026-01-05T{times[0]}", "rework": rework}
    session = client.post(f"/api/orders/{order}/steps/1/start", json=start)
    assert session.status_code == 201, session.text
    finish = {"at": f"2026-01-05T{times[1]}", "good": good, "scrap": scrap}
    response = client.post(f"/api/sessions/{session.json()['id']}/finish", json=finish)
    assert response.status_code == 200, response.text
    data: dict[str, Any] = response.json()
    return data


def test_cost_rounds_only_the_sums_half_up(client: TestClient) -> None:
    # 2 sessões de 1 min a 90/h = 3,0 (cada uma, 1,5, daria 2 + 2 = 4).
    order = _released(client, 2, rate=90, unit_cost=100)
    _run(client, order, ("08:00", "08:01"), good=1)
    assert client.get(f"/api/orders/{order}/cost").json() == {"error": "INVALID_STATE"}
    _run(client, order, ("08:01", "08:02"), good=1)
    assert client.get(f"/api/orders/{order}/cost").json() == {
        "material_cost": 200,
        "machine_cost": 3,
        "total_cost": 203,
        "unit_cost": 102,  # 101,5
    }
    assert client.get("/api/orders/999/cost").status_code == 404


def test_cost_counts_rework_and_ignores_reversed(client: TestClient) -> None:
    order = _released(client, 2, rate=30, unit_cost=7)
    reversed_one = _run(client, order, ("08:00", "09:00"), good=1)
    response = client.post(f"/api/sessions/{reversed_one['id']}/reverse", json={"reason": "erro"})
    assert response.status_code == 200
    _run(client, order, ("09:00", "09:00"), good=1)
    _run(client, order, ("09:00", "09:01"), good=0, rework=True)  # 0,5 -> 1
    _run(client, order, ("09:01", "09:01"), good=0, scrap=1)
    assert client.get(f"/api/orders/{order}/cost").json() == {
        "material_cost": 14,
        "machine_cost": 1,
        "total_cost": 15,
        "unit_cost": 15,
    }


def test_no_good_pieces_has_no_unit_cost_and_no_lot(client: TestClient) -> None:
    order = _released(client, 1, rate=60, unit_cost=5)
    _run(client, order, ("08:00", "08:10"), good=0, scrap=1)
    assert client.get(f"/api/orders/{order}/cost").json() == {
        "material_cost": 5,
        "machine_cost": 10,
        "total_cost": 15,
        "unit_cost": None,
    }
    assert client.get(f"/api/serials/OP-{order}-0001").status_code == 404
