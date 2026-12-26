import random

from conftest import Api

from app.timeutil import LAST_MINUTE, WEEK, allocate, planned_minutes, weekly_intervals


def test_schedule(api: Api) -> None:
    raw = api.raw()
    night = [
        {"weekday": 6, "start": "22:00", "end": "02:00"},
        {"weekday": 0, "start": "02:00", "end": "03:00"},
        {"weekday": 0, "start": "08:00", "end": "09:00"},
    ]
    m1, m2 = api.machine(shifts=night), api.machine()
    product = api.made({raw: 1}, [m1, m2])
    normal = api.order(product, 58, due="2025-01-06T08:05")  # 300 min por etapa
    urgent = api.order(product, 2, priority=1)
    before = api.get("/orders")
    result = api.post(
        "/schedule", {"from": "2025-01-05T12:00", "order_ids": [normal, urgent]}, 200
    )
    assert api.get("/orders") == before
    assert [(op["order_id"], op["seq"]) for op in result["operations"]] == [
        (urgent, 1), (urgent, 2), (normal, 1), (normal, 2)
    ]  # fmt: skip
    assert result["operations"][2] == {
        "order_id": normal, "seq": 1, "machine_id": m1,
        "start": "2025-01-05T22:20", "end": "2025-01-06T08:20",
        "segments": [
            {"start": "2025-01-05T22:20", "end": "2025-01-06T03:00"},
            {"start": "2025-01-06T08:00", "end": "2025-01-06T08:20"},
        ],
    }  # fmt: skip
    assert result["operations"][3]["start"] == "2025-01-06T08:20"
    assert result["late"] == [{"order_id": normal, "minutes_late": 315}]


def test_schedule_errors(api: Api) -> None:
    raw = api.raw(5)
    idle = api.order(api.made({raw: 1}, [api.machine(shifts=[])]), 1)
    huge = api.order(api.made({raw: 1}, [api.machine()]), 10**15)
    body = {"from": "2025-01-05T12:00", "order_ids": [idle]}
    api.fail("/schedule", body, 409, "NO_CAPACITY")
    api.fail("/schedule", {**body, "order_ids": [huge]}, 409, "NO_CAPACITY")
    for ids in ([], [idle, idle], [99], None):
        api.fail("/schedule", {**body, "order_ids": ids}, 422, "INVALID")
    api.post(f"/orders/{idle}/cancel", None, 200)
    api.fail("/schedule", body, 409, "INVALID_STATE")


def test_calendar_against_brute_force() -> None:
    rng = random.Random(7)
    checked = 0
    while checked < 60:
        shifts = [
            (rng.randrange(7), rng.randrange(0, 1440, 60), rng.randrange(0, 1440, 60))
            for _ in range(rng.randint(1, 5))
        ]
        weekly = weekly_intervals(shifts)
        if weekly is None:
            continue
        checked += 1
        working = {minute for start, end in weekly for minute in range(start, end)}
        origin = 100 * WEEK + rng.randrange(WEEK)
        duration = rng.randint(1, 2500)
        minutes: list[int] = []
        moment = origin
        while len(minutes) < duration:
            if moment % WEEK in working:
                minutes.append(moment)
            moment += 1
        segments = allocate(weekly, origin, duration)
        assert segments is not None
        assert [m for start, end in segments for m in range(start, end)] == minutes
        assert all(a[1] < b[0] for a, b in zip(segments, segments[1:], strict=False))
        assert planned_minutes(weekly, origin, moment) == duration


def test_end_of_calendar() -> None:
    assert allocate([(0, WEEK)], LAST_MINUTE - 5, 6) is None
    assert allocate([(0, WEEK)], LAST_MINUTE - 5, 5) == [(LAST_MINUTE - 5, LAST_MINUTE)]
