import pytest
from conftest import Api

T8, T9, T10 = "2024-01-02T08:00", "2024-01-02T09:00", "2024-01-02T10:00"


@pytest.fixture
def order(api: Api) -> int:
    """Ordem liberada de 10 peças, com duas etapas em máquinas distintas."""
    raw = api.raw()
    api.receive(raw, 100)
    return api.order(api.made({raw: 1}, [(api.machine(), 0, 1), (api.machine(), 0, 1)]), 10)


def statuses(api: Api, order: int) -> tuple[str, list[str]]:
    view = api.get(f"/orders/{order}")
    return view["status"], [step["status"] for step in view["steps"]]


def test_start_consumes_and_reports_session(api: Api, order: int) -> None:
    body = {"operator": " Ana ", "at": T8}
    assert api.post(f"/orders/{order}/steps/1/start", body) == {
        "id": 1,
        "order_id": order,
        "seq": 1,
        "operator": "Ana",
        "rework": False,
        "status": "running",
        "started_at": T8,
        "finished_at": None,
        "worked_minutes": None,
        "good": None,
        "scrap": None,
    }
    stock = api.get("/stock/1")
    assert (stock["on_hand"], stock["reserved"]) == (90, 0)
    assert api.get(f"/orders/{order}")["reservations"] == []
    assert statuses(api, order) == ("in_progress", ["in_progress", "pending"])
    api.fails(f"/orders/{order}/cancel", None, 409, "INVALID_STATE")


def test_start_errors(api: Api, order: int) -> None:
    path = f"/orders/{order}/steps/1/start"
    body = {"operator": "ana", "at": T8}
    api.fails(f"/orders/{order}/steps/3/start", {}, 404, "NOT_FOUND")
    for change in ({"operator": ""}, {"at": "x"}, {"rework": 1}):
        api.fails(path, {**body, **change}, 422, "INVALID")
    api.fails(path, {**body, "rework": True}, 409, "STEP_NOT_READY")
    api.fails(f"/orders/{order}/steps/2/start", body, 409, "STEP_NOT_READY")
    assert statuses(api, order)[0] == "released"
    draft = api.order(api.get(f"/orders/{order}")["product_id"], 1, release=False)
    api.fails(f"/orders/{draft}/steps/1/start", body, 409, "INVALID_STATE")
    api.start(order, 1, "ana", T8)
    api.fails(path, {**body, "operator": " ANA "}, 409, "OPERATOR_BUSY")
    api.fails(path, {**body, "operator": "bia"}, 409, "MACHINE_BUSY")


def test_pauses(api: Api, order: int) -> None:
    session = api.start(order, 1, "ana", T8)
    path = f"/sessions/{session}"
    api.fails(path + "/resume", {"at": T9}, 409, "INVALID_STATE")
    api.fails(path + "/pause", {"at": T9}, 422, "INVALID")
    paused = api.post(path + "/pause", {"at": T9, "reason": "almoço"}, 200)
    assert (paused["status"], paused["worked_minutes"]) == ("paused", None)
    api.fails(path + "/pause", {"at": T9, "reason": "x"}, 409, "INVALID_STATE")
    api.fails(path + "/resume", {"at": T8}, 422, "INVALID")
    assert api.post(path + "/resume", {"at": T10}, 200)["status"] == "running"
    api.post(path + "/pause", {"at": "2024-01-02T10:30", "reason": "x"}, 200)
    done = api.finish(session, "2024-01-02T18:00", 4, 1)
    assert (done["worked_minutes"], done["good"], done["scrap"]) == (90, 4, 1)
    assert done["finished_at"] == "2024-01-02T18:00"
    body = {"at": "2024-01-02T18:00", "good": 0, "scrap": 0}
    api.fails(path + "/finish", body, 409, "INVALID_STATE")


def test_finish_limits_and_completion(api: Api, order: int) -> None:
    session = api.start(order, 1, "ana", T8)
    path = f"/sessions/{session}/finish"
    api.fails(path, {"at": T9, "good": -1, "scrap": 0}, 422, "INVALID")
    api.fails(path, {"at": T9, "good": 10, "scrap": 1}, 409, "QUANTITY_EXCEEDED")
    api.finish(session, T9, 6)
    api.work(order, 2, 6)
    assert statuses(api, order) == ("in_progress", ["in_progress", "in_progress"])
    body = {"operator": "ana", "at": T9}
    api.fails(f"/orders/{order}/steps/2/start", body, 409, "STEP_NOT_READY")
    api.work(order, 1, 0, 4)
    assert statuses(api, order) == ("done", ["done", "done"])
    view = api.get(f"/orders/{order}")
    assert (view["good"], view["scrap"]) == (6, 4)
    api.fails(f"/orders/{order}/steps/1/start", body, 409, "INVALID_STATE")
    api.fails("/sessions/1/reverse", {"reason": "x"}, 409, "INVALID_STATE")


def test_all_scrap_completes_without_lot(api: Api, order: int) -> None:
    api.work(order, 1, 0, 10)
    assert statuses(api, order) == ("done", ["done", "done"])
    product = api.get(f"/orders/{order}")["product_id"]
    assert api.get(f"/stock/{product}")["lots"] == []
    assert api.get(f"/orders/{order}/cost")["unit_cost"] is None


def test_open_rework_delays_completion(api: Api, order: int) -> None:
    api.work(order, 1, 10)
    api.fails(f"/orders/{order}/steps/1/start", {"operator": "a", "at": T8}, 409, "INVALID_STATE")
    rework = api.start(order, 1, "bia", T8, rework=True)
    api.work(order, 2, 10)
    assert statuses(api, order) == ("in_progress", ["done", "done"])
    body = {"at": T9, "good": 1, "scrap": 0}
    api.fails(f"/sessions/{rework}/finish", body, 422, "INVALID")
    api.finish(rework, T10, 0)
    assert statuses(api, order)[0] == "done"


def test_reverse(api: Api, order: int) -> None:
    first, extra = api.work(order, 1, 5), api.work(order, 1, 5)
    api.fails(f"/sessions/{first}/reverse", {}, 422, "INVALID")
    second = api.start(order, 2, "ana", T8)
    api.fails(f"/sessions/{second}/reverse", {"reason": "x"}, 409, "INVALID_STATE")
    api.fails(f"/sessions/{extra}/reverse", {"reason": "x"}, 409, "REVERSAL_BLOCKED")
    api.finish(second, T9, 5)
    result = api.post(f"/sessions/{extra}/reverse", {"reason": "x"}, 200)
    assert (result["status"], result["good"], result["worked_minutes"]) == ("reversed", 5, 60)
    assert statuses(api, order) == ("in_progress", ["in_progress", "in_progress"])
    api.fails(f"/sessions/{first}/reverse", {"reason": "x"}, 409, "REVERSAL_BLOCKED")
    api.post(f"/sessions/{second}/reverse", {"reason": "x"}, 200)
    assert statuses(api, order)[1] == ["in_progress", "pending"]
    assert api.get("/stock/1")["on_hand"] == 90
