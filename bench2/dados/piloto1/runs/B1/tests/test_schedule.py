from typing import Any

from fastapi.testclient import TestClient

from tests.helpers import add_routing, make_machine, make_made, make_order, make_raw

# 2026-01-05 é uma segunda-feira.


def _shift(weekday: int, start: str, end: str) -> dict[str, Any]:
    return {"weekday": weekday, "start": start, "end": end}


def _product(client: TestClient, steps: list[tuple[int, int, int]]) -> int:
    raw = make_raw(client)
    product = make_made(client, components=[(raw["id"], 1)])["id"]
    add_routing(client, product, steps)
    return int(product)


def _schedule(client: TestClient, start: str, ids: list[int]) -> dict[str, Any]:
    response = client.post("/api/schedule", json={"from": start, "order_ids": ids})
    assert response.status_code == 200, response.text
    data: dict[str, Any] = response.json()
    return data


def _spans(operation: dict[str, Any]) -> list[tuple[str, str]]:
    return [(item["start"], item["end"]) for item in operation["segments"]]


def test_night_shift_across_week_boundary(client: TestClient) -> None:
    shifts = [_shift(6, "22:00", "06:00"), _shift(0, "06:00", "07:00")]
    machine = make_machine(client, shifts=shifts)["id"]
    product = _product(client, [(machine, 0, 1)])
    order = make_order(client, product, 600, due="2026-01-12T07:00")["id"]
    # dom 22:00 -> seg 07:00 são 540 min contínuos; faltam 60 no domingo seguinte.
    data = _schedule(client, "2026-01-11T21:00", [order])
    assert _spans(data["operations"][0]) == [
        ("2026-01-11T22:00", "2026-01-12T07:00"),
        ("2026-01-18T22:00", "2026-01-18T23:00"),
    ]
    assert data["late"] == [{"order_id": order, "minutes_late": 6 * 1440 + 16 * 60}]


def test_full_coverage_is_one_segment(client: TestClient) -> None:
    shifts = [
        _shift(day, start, end)
        for day in range(7)
        for start, end in (("00:00", "12:00"), ("12:00", "00:00"))
    ]
    machine = make_machine(client, shifts=shifts)["id"]
    product = _product(client, [(machine, 0, 1)])
    order = make_order(client, product, 3 * 10080)["id"]
    data = _schedule(client, "2026-01-07T10:30", [order])
    assert _spans(data["operations"][0]) == [("2026-01-07T10:30", "2026-01-28T10:30")]


def test_priority_machine_queue_and_step_order(client: TestClient) -> None:
    first, second = make_machine(client)["id"], make_machine(client)["id"]
    product = _product(client, [(first, 10, 5), (second, 0, 1)])
    low = make_order(client, product, 2, priority=2, due="2026-01-05T08:30")["id"]
    high = make_order(client, product, 4, priority=1, due="2026-01-05T08:34")["id"]
    data = _schedule(client, "2026-01-05T07:00", [low, high])
    found = [(op["order_id"], op["seq"], op["start"], op["end"]) for op in data["operations"]]
    assert found == [
        (high, 1, "2026-01-05T08:00", "2026-01-05T08:30"),
        (high, 2, "2026-01-05T08:30", "2026-01-05T08:34"),
        (low, 1, "2026-01-05T08:30", "2026-01-05T08:50"),
        (low, 2, "2026-01-05T08:50", "2026-01-05T08:52"),
    ]
    assert data["late"] == [{"order_id": low, "minutes_late": 22}]


def test_errors_and_their_order(client: TestClient) -> None:
    idle = make_machine(client, shifts=[])["id"]
    product = _product(client, [(idle, 0, 1)])
    order = make_order(client, product)["id"]
    cancelled = make_order(client, product)["id"]
    client.post(f"/api/orders/{cancelled}/cancel")
    cases: list[tuple[list[Any], int]] = [
        ([], 422),
        ([order, order], 422),
        ([True], 422),
        ([float(order)], 422),
        ([cancelled, 999], 422),
        ([cancelled, order], 409),
    ]
    for ids, status in cases:
        response = client.post("/api/schedule", json={"from": "2026-01-05T08:00", "order_ids": ids})
        assert response.status_code == status, ids
    assert response.json() == {"error": "INVALID_STATE"}
    response = client.post(
        "/api/schedule", json={"from": "2026-01-05T08:00", "order_ids": [order]}
    )
    assert response.json() == {"error": "NO_CAPACITY"}


def test_absurd_quantity_is_rejected(client: TestClient) -> None:
    machine = make_machine(client, shifts=[_shift(0, "08:00", "08:01")])["id"]
    product = _product(client, [(machine, 0, 1)])
    order = make_order(client, product, 10**9)["id"]
    body = {"from": "2026-01-05T08:00", "order_ids": [order]}
    assert client.post("/api/schedule", json=body).status_code == 422
