"""Máquinas, turnos e roteiro."""

from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.core.db import read_tx
from app.machines import weekly_intervals
from tests.helpers import make_machine, make_made, make_raw


def _shift(weekday: int, start: str, end: str) -> dict[str, Any]:
    return {"weekday": weekday, "start": start, "end": end}


def _intervals(db_path: str, machine_id: int) -> list[tuple[int, int]]:
    with read_tx(db_path) as conn:
        return weekly_intervals(conn, machine_id)


def test_create_machine_echoes_shifts(client: TestClient) -> None:
    shifts = [_shift(1, "08:00", "12:00"), _shift(0, "08:00", "12:00")]
    body = {"name": "  Torno ", "hourly_rate": 0, "shifts": shifts}
    response = client.post("/api/machines", json=body)
    assert response.status_code == 201
    assert response.json() == {"id": 1, "name": "Torno", "hourly_rate": 0, "shifts": shifts}


def test_sunday_wrap_is_split_and_not_merged_across_week(client: TestClient, db_path: str) -> None:
    shifts = [_shift(6, "22:00", "02:00"), _shift(0, "02:00", "03:00")]
    machine = make_machine(client, shifts=shifts)
    assert _intervals(db_path, machine["id"]) == [(0, 180), (9960, 10080)]


def test_touching_shifts_merge_and_midnight_end(client: TestClient, db_path: str) -> None:
    shifts = [_shift(0, "12:00", "13:00"), _shift(0, "08:00", "12:00"), _shift(6, "23:00", "00:00")]
    machine = make_machine(client, shifts=shifts)
    assert _intervals(db_path, machine["id"]) == [(480, 780), (10020, 10080)]
    assert _intervals(db_path, make_machine(client, shifts=[])["id"]) == []


@pytest.mark.parametrize(
    "shifts",
    [
        [_shift(0, "08:00", "08:00")],
        [_shift(0, "08:00", "12:00"), _shift(0, "11:59", "13:00")],
        [_shift(6, "22:00", "02:00"), _shift(0, "01:00", "03:00")],
        [_shift(0, "22:00", "02:00"), _shift(1, "01:00", "03:00")],
        [_shift(7, "08:00", "09:00")],
        [_shift(0, "8:00", "09:00")],
        [_shift(0, "08:00", "24:00")],
        "x",
    ],
)
def test_invalid_shifts(client: TestClient, shifts: Any) -> None:
    body = {"name": "M", "hourly_rate": 1, "shifts": shifts}
    response = client.post("/api/machines", json=body)
    assert (response.status_code, response.json()) == (422, {"error": "INVALID"})


@pytest.mark.parametrize("rate", [-1, 1.0, True, "1", None])
def test_invalid_rate(client: TestClient, rate: Any) -> None:
    body = {"name": "M", "hourly_rate": rate, "shifts": []}
    assert client.post("/api/machines", json=body).status_code == 422


def test_routing_versions_and_errors(client: TestClient) -> None:
    machine = make_machine(client)["id"]
    made = make_made(client)["id"]
    step = {"machine_id": machine, "setup_minutes": 0, "minutes_per_unit": 1}
    url = f"/api/products/{made}/routing"
    for version in (1, 2):
        response = client.post(url, json={"steps": [step, step]})
        assert response.status_code == 201
        assert response.json()["version"] == version
        assert [item["seq"] for item in response.json()["steps"]] == [1, 2]
    bad = [
        [],
        [{**step, "machine_id": 999}],
        [{**step, "setup_minutes": -1}],
        [{**step, "minutes_per_unit": 0}],
        [step, {}],
    ]
    for steps in bad:
        assert client.post(url, json={"steps": steps}).status_code == 422
    raw = make_raw(client)["id"]
    assert client.post(f"/api/products/{raw}/routing", json={"steps": [step]}).status_code == 422
    assert client.post("/api/products/999/routing", json={}).status_code == 404
