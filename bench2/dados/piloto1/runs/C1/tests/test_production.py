from typing import Any

import pytest
from conftest import Api


def shift(weekday: Any, start: Any, end: Any) -> dict[str, Any]:
    return {"weekday": weekday, "start": start, "end": end}


@pytest.mark.parametrize(
    "shifts",
    [
        None,
        [1],
        [shift(7, "08:00", "09:00")],
        [shift(0, "8:00", "09:00")],
        [shift(0, " 08:00", "09:00")],
        [shift(0, "08:00", "24:00")],
        [shift(0, "08:00", "08:00")],
        [shift(0, "08:00", "10:00"), shift(0, "09:59", "11:00")],
        [shift(6, "22:00", "06:00"), shift(0, "05:59", "07:00")],
    ],
)
def test_invalid_shifts(api: Api, shifts: Any) -> None:
    api.fail("/machines", {"name": "M", "hourly_rate": 0, "shifts": shifts}, 422, "INVALID")


def test_valid_shifts(api: Api) -> None:
    shifts = [shift(6, "22:00", "06:00"), shift(0, "06:00", "07:00")]
    body = {"name": "M", "hourly_rate": 0, "shifts": shifts}
    assert api.post("/machines", body) == {"id": 1, **body}


def test_routing(api: Api) -> None:
    machine, made, raw = api.machine(), api.product(), api.raw()
    step = {"machine_id": machine, "setup_minutes": 0, "minutes_per_unit": 1}
    expected = {"version": 1, "steps": [{"seq": 1, **step}, {"seq": 2, **step}]}
    assert api.post(f"/products/{made}/routing", {"steps": [step, step]}) == expected
    assert api.post(f"/products/{made}/routing", {"steps": [step]})["version"] == 2
    api.fail(f"/products/{raw}/routing", {"steps": [step]}, 422, "INVALID")
    for change in ({"machine_id": 9}, {"setup_minutes": -1}, {"minutes_per_unit": 0}):
        api.fail(f"/products/{made}/routing", {"steps": [{**step, **change}]}, 422, "INVALID")
    api.fail(f"/products/{made}/routing", {"steps": []}, 422, "INVALID")


def test_order_creation_freezes_versions(api: Api) -> None:
    raw, machine, made = api.raw(), api.machine(), api.product()
    body = {"product_id": made, "quantity": 1, "due": "2025-01-01T00:00", "priority": 1}
    api.fail("/orders", body, 409, "BOM_MISSING")
    bom = {"items": [{"component_id": raw, "quantity": 1}]}
    api.post(f"/products/{made}/bom", bom)
    api.fail("/orders", body, 409, "ROUTING_MISSING")
    step = {"machine_id": machine, "setup_minutes": 0, "minutes_per_unit": 1}
    api.post(f"/products/{made}/routing", {"steps": [step]})
    order = api.post("/orders", body)
    assert order == {
        "id": 1, **body, "status": "draft", "bom_version": 1, "routing_version": 1,
        "good": 0, "scrap": 0,
        "steps": [{"seq": 1, **step, "good": 0, "scrap": 0, "status": "pending"}],
        "reservations": [],
    }  # fmt: skip
    api.post(f"/products/{made}/bom", bom)
    api.post(f"/products/{made}/routing", {"steps": [step, step]})
    assert api.get("/orders/1") == order
    assert api.get("/orders") == [order]
    for change in ({"product_id": raw}, {"priority": 6}, {"due": "x"}, {"quantity": 0}):
        api.fail("/orders", {**body, **change}, 422, "INVALID")
    api.get("/orders/9", 404)


def test_release_and_cancel(api: Api) -> None:
    r1, r2 = api.raw(5), api.raw(3)
    second = api.receive(r1, "L2", 5)
    blocked = api.receive(r1, "L0", 50, "2024-01-01T00:00")
    api.post(f"/lots/{blocked}/block", None, 200)
    product = api.made({r2: 1, r1: 3}, [api.machine()])
    too_big = api.order(product, 4)
    api.fail(f"/orders/{too_big}/release", None, 409, "INSUFFICIENT_STOCK")
    assert api.get(f"/stock/{r2}")["reserved"] == 0
    order = api.released(product, 3)
    view = api.get(f"/orders/{order}")
    assert [(r["product_id"], r["quantity"]) for r in view["reservations"]] == [
        (r1, 5), (r1, 4), (r2, 3)
    ]  # fmt: skip
    assert view["reservations"][1]["lot_id"] == second
    cancelled = api.post(f"/orders/{order}/cancel", None, 200)
    assert (cancelled["status"], cancelled["reservations"]) == ("cancelled", [])
    assert api.get(f"/stock/{r1}")["reserved"] == 0
    api.fail(f"/orders/{order}/cancel", None, 409, "INVALID_STATE")


def test_session_lifecycle(api: Api) -> None:
    raw = api.raw(10)
    order = api.released(api.made({raw: 1}, [api.machine()]), 10)
    session = api.start(order, 1, "2025-01-06T08:00", " Ana ")
    assert api.get(f"/stock/{raw}")["on_hand"] == 0
    view = api.get(f"/orders/{order}")
    assert (view["status"], view["reservations"]) == ("in_progress", [])
    assert view["steps"][0]["status"] == "in_progress"
    api.fail(f"/orders/{order}/cancel", None, 409, "INVALID_STATE")
    path = f"/sessions/{session}"
    api.fail(f"{path}/resume", {"at": "2025-01-06T08:10"}, 409, "INVALID_STATE")
    api.fail(f"{path}/pause", {"at": "2025-01-06T07:59", "reason": "x"}, 422, "INVALID")
    api.fail(f"{path}/pause", {"at": "2025-01-06T08:10"}, 422, "INVALID")
    paused = api.post(f"{path}/pause", {"at": "2025-01-06T08:10", "reason": "café"}, 200)
    assert paused == {
        "id": session, "order_id": order, "seq": 1, "operator": "Ana", "rework": False,
        "status": "paused", "started_at": "2025-01-06T08:00", "finished_at": None,
        "worked_minutes": None, "good": None, "scrap": None,
    }  # fmt: skip
    api.fail(f"{path}/pause", {"at": "2025-01-06T08:10", "reason": "x"}, 409, "INVALID_STATE")
    api.post(f"{path}/resume", {"at": "2025-01-06T08:30"}, 200)
    api.post(f"{path}/pause", {"at": "2025-01-06T08:35", "reason": "fim"}, 200)
    too_much = {"at": "2025-01-06T09:00", "good": 10, "scrap": 1}
    api.fail(f"{path}/finish", too_much, 409, "QUANTITY_EXCEEDED")
    done = api.finish(session, "2025-01-06T09:00", 4, 1)
    assert (done["worked_minutes"], done["finished_at"]) == (15, "2025-01-06T09:00")
    again = {"at": "2025-01-06T09:00", "good": 0, "scrap": 0}
    api.fail(f"{path}/finish", again, 409, "INVALID_STATE")


def test_start_checks_in_order(api: Api) -> None:
    raw, m1, m2 = api.raw(100), api.machine(), api.machine()
    order = api.released(api.made({raw: 1}, [m1, m2]), 2)
    other = api.released(api.made({raw: 1}, [m1]), 2)
    draft = api.order(api.made({raw: 1}, [m1]), 2)
    at = "2025-01-06T08:00"
    body = {"operator": "Ana", "at": at}
    api.fail(f"/orders/{draft}/steps/1/start", body, 409, "INVALID_STATE")
    api.fail(f"/orders/{order}/steps/3/start", {}, 404, "NOT_FOUND")
    api.fail(f"/orders/{order}/steps/1/start", {**body, "rework": 1}, 422, "INVALID")
    api.fail(f"/orders/{order}/steps/1/start", {**body, "rework": True}, 409, "STEP_NOT_READY")
    api.fail(f"/orders/{order}/steps/2/start", body, 409, "STEP_NOT_READY")
    session = api.start(order, 1, at)
    api.fail(f"/orders/{other}/steps/1/start", {**body, "operator": " ANA"}, 409, "OPERATOR_BUSY")
    api.fail(f"/orders/{other}/steps/1/start", {**body, "operator": "Bia"}, 409, "MACHINE_BUSY")
    api.finish(session, at, 2)
    api.fail(f"/orders/{order}/steps/1/start", body, 409, "INVALID_STATE")


def test_all_scrap_completes_order_without_lot(api: Api) -> None:
    product = api.made({api.raw(5): 1}, [api.machine(), api.machine()])
    order = api.released(product, 5)
    api.run(order, 1, 0, 5)
    view = api.get(f"/orders/{order}")
    assert (view["status"], view["good"], view["scrap"]) == ("done", 0, 5)
    assert [step["status"] for step in view["steps"]] == ["done", "done"]
    assert api.get(f"/stock/{product}")["lots"] == []
    assert api.get(f"/orders/{order}/cost")["unit_cost"] is None


def test_open_rework_delays_completion(api: Api) -> None:
    product = api.made({api.raw(5): 1}, [api.machine(), api.machine()])
    order = api.released(product, 5)
    api.run(order, 1, 5)
    rework = api.start(order, 1, "2025-01-06T10:00", "Bia", rework=True)
    api.run(order, 2, 4, 1)
    view = api.get(f"/orders/{order}")
    assert view["status"] == "in_progress"
    assert [step["status"] for step in view["steps"]] == ["done", "done"]
    body = {"at": "2025-01-06T11:00", "good": 1, "scrap": 0}
    api.fail(f"/sessions/{rework}/finish", body, 422, "INVALID")
    api.finish(rework, "2025-01-06T11:00", 0)
    assert api.get(f"/orders/{order}")["status"] == "done"
    api.fail(f"/sessions/{rework}/reverse", {"reason": "x"}, 409, "INVALID_STATE")


def test_reverse(api: Api) -> None:
    raw = api.raw(5)
    order = api.released(api.made({raw: 1}, [api.machine(), api.machine()]), 5)
    first, second = api.run(order, 1, 3), api.run(order, 1, 2)
    following = api.start(order, 2, "2025-01-06T10:00")
    api.fail(f"/sessions/{first}/reverse", {"reason": "x"}, 409, "REVERSAL_BLOCKED")
    api.finish(following, "2025-01-06T11:00", 3)
    api.fail(f"/sessions/{first}/reverse", {"reason": "x"}, 409, "REVERSAL_BLOCKED")
    api.fail(f"/sessions/{first}/reverse", {}, 422, "INVALID")
    reversed_ = api.post(f"/sessions/{second}/reverse", {"reason": "erro"}, 200)
    assert (reversed_["status"], reversed_["good"]) == ("reversed", 2)
    view = api.get(f"/orders/{order}")
    assert view["steps"][0]["good"] == 3
    assert [step["status"] for step in view["steps"]] == ["in_progress", "in_progress"]
    api.fail(f"/sessions/{second}/reverse", {"reason": "x"}, 409, "INVALID_STATE")
    api.post(f"/sessions/{following}/reverse", {"reason": "erro"}, 200)
    assert api.get(f"/orders/{order}")["steps"][1]["status"] == "pending"
    assert api.get(f"/stock/{raw}")["on_hand"] == 0
