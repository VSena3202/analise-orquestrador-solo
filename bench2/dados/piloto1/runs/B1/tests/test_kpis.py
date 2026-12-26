from typing import Any

from fastapi.testclient import TestClient

from tests.helpers import add_routing, make_machine, make_made, make_order, make_raw, receive

_NIGHT = [{"weekday": 6, "start": "22:00", "end": "06:00"}]


def _setup(client: TestClient, minutes_per_unit: int = 3) -> tuple[int, int, int]:
    raw = make_raw(client)["id"]
    receive(client, raw, 100)
    product = make_made(client, components=[(raw, 1)])["id"]
    machine = make_machine(client, shifts=_NIGHT)["id"]
    add_routing(client, product, [(machine, 0, minutes_per_unit)])
    order = make_order(client, product, 10)["id"]
    assert client.post(f"/api/orders/{order}/release").status_code == 200
    return int(machine), int(order), int(product)


def _post(client: TestClient, url: str, body: dict[str, Any]) -> dict[str, Any]:
    response = client.post(url, json=body)
    assert response.status_code in (200, 201), response.text
    data: dict[str, Any] = response.json()
    return data


def _start(client: TestClient, order: int, at: str, rework: bool = False) -> int:
    body = {"operator": "ana", "at": at, "rework": rework}
    return int(_post(client, f"/api/orders/{order}/steps/1/start", body)["id"])


def _finish(client: TestClient, session: int, at: str, good: int = 0, scrap: int = 0) -> None:
    _post(client, f"/api/sessions/{session}/finish", {"at": at, "good": good, "scrap": scrap})


def _kpis(client: TestClient, machine: int, since: str, until: str) -> dict[str, Any]:
    response = client.get(f"/api/machines/{machine}/kpis", params={"from": since, "to": until})
    assert response.status_code == 200, response.text
    data: dict[str, Any] = response.json()
    return data


def test_clipping_pauses_rework_and_frozen_routing(client: TestClient) -> None:
    machine, order, product = _setup(client)
    add_routing(client, product, [(machine, 0, 100)])  # não vale para a ordem já criada
    session = _start(client, order, "2026-01-11T23:00")
    _post(client, f"/api/sessions/{session}/pause", {"at": "2026-01-11T23:30", "reason": "x"})
    _post(client, f"/api/sessions/{session}/resume", {"at": "2026-01-11T23:50"})
    _finish(client, session, "2026-01-12T00:20", good=7, scrap=1)
    rework = _start(client, order, "2026-01-12T01:00", rework=True)
    _finish(client, rework, "2026-01-12T01:10")

    # Período corta a sessão: 23:00 fica de fora até 23:15 -> 15 + 30 + 10 de rework.
    # Turno: dom 23:15 -> seg 06:00 = 405. performance = 8*3/45.
    assert _kpis(client, machine, "2026-01-11T23:15", "2026-01-12T07:00") == {
        "planned_minutes": 405,
        "worked_minutes": 55,
        "rework_minutes": 10,
        "good": 7,
        "scrap": 1,
        "availability": 0.1358,
        "performance": 0.5333,
        "quality": 0.875,
        "oee": 0.0634,  # 55/405 * 24/45 * 7/8 = 0,063374
    }
    # finished_at em [from, to): no limite superior não conta.
    data = _kpis(client, machine, "2026-01-11T23:00", "2026-01-12T00:20")
    assert (data["worked_minutes"], data["good"], data["performance"]) == (60, 0, 0.0)
    assert (data["quality"], data["oee"]) == (None, None)


def test_half_rounds_up_and_reversed_is_ignored(client: TestClient) -> None:
    machine, order, _ = _setup(client, minutes_per_unit=1)
    session = _start(client, order, "2026-01-12T07:00")
    _finish(client, session, "2026-01-12T07:01", good=1)
    wrong = _start(client, order, "2026-01-12T07:01")
    _finish(client, wrong, "2026-01-12T07:30", good=1)
    _post(client, f"/api/sessions/{wrong}/reverse", {"reason": "erro"})
    # Turno de 05:28 a 06:00 = 32 min; availability = 1/32 = 0,03125.
    data = _kpis(client, machine, "2026-01-12T05:28", "2026-01-12T07:01")
    assert (data["planned_minutes"], data["worked_minutes"]) == (32, 1)
    assert data["availability"] == 0.0313
    assert data["good"] == 0
    data = _kpis(client, machine, "2026-01-12T05:28", "2026-01-12T07:40")
    assert (data["worked_minutes"], data["good"]) == (1, 1)


def test_long_period_and_errors(client: TestClient) -> None:
    machine = make_machine(client, shifts=_NIGHT)["id"]
    data = _kpis(client, machine, "2026-01-05T00:00", "2036-01-07T00:00")
    # 522 semanas inteiras; a primeira madrugada de segunda entra pela virada.
    assert data["planned_minutes"] == 522 * 480
    assert (data["availability"], data["performance"], data["oee"]) == (0.0, None, None)
    url = f"/api/machines/{machine}/kpis"
    same = {"from": "2026-01-05T00:00", "to": "2026-01-05T00:00"}
    assert client.get(url, params=same).status_code == 422
    assert client.get(url).status_code == 422
    assert client.get("/api/machines/999/kpis").status_code == 404
