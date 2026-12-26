from typing import Any

import pytest
from conftest import Api

from app.clock import WEEK, allocate, shift_minutes


def plan(api: Api, orders: list[int], begin: str = "2024-01-01T00:00") -> Any:
    """2024-01-01 foi uma segunda-feira."""
    return api.post("/schedule", {"from": begin, "order_ids": orders}, 200)


def day(number: int, time: str) -> str:
    return f"2024-01-{number:02d}T{time}"


def product(api: Api, *steps: tuple[int, int, int]) -> int:
    return api.made({api.raw(): 1}, list(steps))


def test_sequence_and_late_orders(api: Api) -> None:
    m1, m2 = api.machine(), api.machine()
    item = product(api, (m1, 60, 60), (m2, 0, 30))
    normal = api.order(item, 10, release=False, due=day(2, "12:00"))
    urgent = api.order(item, 1, release=False, priority=1, due=day(1, "10:30"))
    result = plan(api, [normal, urgent])
    summary = [
        (op["order_id"], op["seq"], op["start"], op["end"], len(op["segments"]))
        for op in result["operations"]
    ]
    assert summary == [
        (urgent, 1, day(1, "08:00"), day(1, "10:00"), 1),
        (urgent, 2, day(1, "10:00"), day(1, "10:30"), 1),
        (normal, 1, day(1, "10:00"), day(2, "12:00"), 2),
        (normal, 2, day(2, "12:00"), day(2, "17:00"), 1),
    ]
    assert result["operations"][2]["segments"] == [
        {"start": day(1, "10:00"), "end": day(1, "17:00")},
        {"start": day(2, "08:00"), "end": day(2, "12:00")},
    ]
    assert result["late"] == [{"order_id": normal, "minutes_late": 300}]
    # Fim de turno não é minuto de turno: começa no dia seguinte.
    after = plan(api, [urgent], day(5, "17:00"))
    assert after["operations"][0]["start"] == day(8, "08:00")


def test_adjacent_shifts_form_one_segment(api: Api) -> None:
    shifts = [
        {"weekday": 6, "start": "22:00", "end": "06:00"},
        {"weekday": 0, "start": "06:00", "end": "10:00"},
    ]
    order = api.order(product(api, (api.machine(shifts=shifts), 0, 60)), 12, release=False)
    operation = plan(api, [order], day(7, "00:00"))["operations"][0]
    assert operation["segments"] == [{"start": day(7, "22:00"), "end": day(8, "10:00")}]


def test_errors(api: Api) -> None:
    order = api.order(product(api, (api.machine(shifts=[]), 0, 1)), 1, release=False)
    for ids in ([], [order, order], [99], ["1"], None):
        api.fails("/schedule", {"from": day(1, "00:00"), "order_ids": ids}, 422, "INVALID")
    body = {"from": day(1, "00:00"), "order_ids": [order]}
    api.fails("/schedule", body, 409, "NO_CAPACITY")
    api.post(f"/orders/{order}/cancel", status=200)
    api.fails("/schedule", body, 409, "INVALID_STATE")


@pytest.mark.parametrize("quantity", [10**15, 2_190_000_000])
def test_end_beyond_calendar_is_invalid(api: Api, quantity: int) -> None:
    order = api.order(product(api, (api.machine(), 0, 1)), quantity, release=False)
    body = {"from": "9999-12-01T00:00", "order_ids": [order]}
    api.fails("/schedule", body, 422, "INVALID")


def test_shift_arithmetic_matches_brute_force() -> None:
    shifts = [(0, 100), (100, 150), (5000, 5600), (10_000, WEEK)]
    worked = [any(s <= t % WEEK < e for s, e in shifts) for t in range(3 * WEEK)]
    for start in range(0, WEEK, 997):
        for end in range(start, 2 * WEEK, 1709):
            assert shift_minutes(shifts, start, end) == sum(worked[start:end])
        for duration in (1, 730, 1500):
            segments = allocate(shifts, start, duration)
            assert sum(e - s for s, e in segments) == duration
            assert all(all(worked[s:e]) for s, e in segments)
            assert sum(worked[start : segments[-1][1]]) == duration
            assert all(a[1] < b[0] for a, b in zip(segments, segments[1:], strict=False))
