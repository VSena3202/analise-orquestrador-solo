from typing import Any

import pytest
from conftest import Api

T9 = "2024-01-02T09:00"
KPI_FIELDS = ("availability", "performance", "quality", "oee")


def inspect(api: Api, serial: str, result: str, status: int = 201) -> Any:
    body = {"result": result, "inspector": "leo", "at": T9}
    return api.post(f"/serials/{serial}/inspections", body, status)


def produce(api: Api, product: int, good: int, scrap: int = 0) -> int:
    order = api.order(product, good + scrap)
    api.work(order, 1, good, scrap)
    return order


def test_produced_lot_and_inspections(api: Api) -> None:
    raw = api.raw()
    api.receive(raw, 10)
    product = api.made({raw: 1}, [(api.machine(), 0, 1)])
    order = produce(api, product, 2, 1)
    lot = api.get(f"/stock/{product}")["lots"][0]
    # 3 * 100 de material + 6000 de máquina, dividido por 2 peças
    assert (lot["lot"], lot["on_hand"], lot["blocked"]) == (f"OP-{order}", 2, True)
    assert lot["unit_cost"] == 3150
    first, second = f"OP-{order}-0001", f"OP-{order}-0002"
    assert api.get(f"/serials/{first}")["status"] == "pending"
    for wrong in (f"OP-{order}-0003", f"OP-{order}-0000", f"OP-{order}-00001", "OP-9-0001", "x"):
        api.get(f"/serials/{wrong}", 404)
    body = {"result": "ok", "inspector": "leo", "at": T9}
    api.fails(f"/serials/{first}/inspections", body, 422, "INVALID")

    unblock = f"/lots/{lot['lot_id']}/unblock"
    created = inspect(api, first, "approved")
    api.fails(unblock, None, 409, "QUALITY_PENDING")
    inspect(api, second, "rejected")
    inspect(api, first, "approved")
    assert api.get(f"/stock/{product}")["available"] == 0
    inspect(api, second, "approved")
    assert api.get(f"/stock/{product}")["available"] == 2
    api.post(unblock, status=200)
    assert api.get(f"/serials/{first}") == {
        "serial": first,
        "product_id": product,
        "order_id": order,
        "lot_id": lot["lot_id"],
        "status": "approved",
        "inspections": [created, {**created, "id": 3}],
    }

    parent = api.made({product: 1}, [(api.machine(), 0, 1)])
    pending = api.order(parent, 1)
    assert inspect(api, first, "rejected", 409) == {"error": "LOT_RESERVED"}
    assert len(api.get(f"/serials/{first}")["inspections"]) == 2
    api.post(f"/orders/{pending}/cancel", status=200)
    inspect(api, first, "rejected")
    assert api.get(f"/serials/{first}")["status"] == "rejected"
    assert api.get(f"/stock/{product}")["lots"][0]["blocked"] is True


def test_trace_and_where_used(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    raw_lot = api.receive(raw, 100)
    part = api.made({raw: 2}, [(machine, 0, 1)])
    part_order = produce(api, part, 3)
    for piece in range(1, 4):
        inspect(api, f"OP-{part_order}-{piece:04d}", "approved")
    part_lot = api.get(f"/stock/{part}")["lots"][0]
    top = api.made({part: 1, raw: 1}, [(machine, 0, 1)])
    top_order = produce(api, top, 2)

    def bought(quantity: int) -> dict[str, Any]:
        return {
            "product_id": raw,
            "lot_id": raw_lot["lot_id"],
            "lot": raw_lot["lot"],
            "quantity": quantity,
            "order_id": None,
            "materials": [],
        }

    assert api.get(f"/trace/OP-{top_order}-0001") == {
        "serial": f"OP-{top_order}-0001",
        "order_id": top_order,
        "materials": [
            bought(2),
            {
                "product_id": part,
                "lot_id": part_lot["lot_id"],
                "lot": part_lot["lot"],
                "quantity": 2,
                "order_id": part_order,
                "materials": [bought(6)],
            },
        ],
    }
    tops = [f"OP-{top_order}-{n:04d}" for n in (1, 2)]
    parts = [f"OP-{part_order}-{n:04d}" for n in (1, 2, 3)]
    assert api.get(f"/lots/{raw_lot['lot_id']}/where-used") == {"serials": parts + tops}
    assert api.get(f"/lots/{part_lot['lot_id']}/where-used") == {"serials": tops}
    api.get("/trace/OP-99-0001", 404)
    api.get("/lots/99/where-used", 404)


def test_cost_rounds_only_the_sum(api: Api) -> None:
    raw, machine = api.raw(7), api.machine(rate=1)
    api.receive(raw, 1)
    api.receive(raw, 9, unit_cost=10)
    order = api.order(api.made({raw: 1}, [(machine, 0, 1)]), 3)
    api.get(f"/orders/{order}/cost", 409)
    for minute, good in (("08:10", 1), ("08:10", 1), ("08:10", 1)):
        session = api.start(order, 1, "ana", "2024-01-02T08:00")
        api.finish(session, f"2024-01-02T{minute}", good)
    # 30 min * 1 / 60 = 0,5 -> 1; 28 / 3 = 9,33 -> 9
    expected = {"material_cost": 27, "machine_cost": 1, "total_cost": 28, "unit_cost": 9}
    assert api.get(f"/orders/{order}/cost") == expected


def test_kpis(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    api.receive(raw, 100)
    order = api.order(api.made({raw: 1}, [(machine, 0, 7)]), 50)
    path = f"/machines/{machine}/kpis"
    api.finish(api.start(order, 1, "ana", "2024-01-02T07:00"), T9, 10, 1)
    rework = api.start(order, 1, "ana", T9, rework=True)
    api.post(f"/sessions/{rework}/pause", {"at": "2024-01-02T09:30", "reason": "x"}, 200)
    api.finish(rework, "2024-01-02T10:00", 0)
    ignored = api.work(order, 1, 5)
    api.post(f"/sessions/{ignored}/reverse", {"reason": "x"}, 200)
    api.start(order, 1, "ana", T9)  # sessão aberta não conta

    result = api.get(path + "?from=2024-01-02T08:00&to=2024-01-03T00:00")
    assert result == {
        "planned_minutes": 540,
        "worked_minutes": 90,
        "rework_minutes": 30,
        "good": 10,
        "scrap": 1,
        "availability": 0.1667,
        "performance": 1.2833,
        "quality": 0.9091,
        "oee": 0.1944,
    }
    # finished_at igual a "to" fica fora do período
    before = api.get(path + "?from=2024-01-02T07:00&to=2024-01-02T09:00")
    assert (before["worked_minutes"], before["good"], before["quality"]) == (120, 0, None)
    empty = api.get(path + "?from=2024-01-06T00:00&to=2024-01-07T00:00")
    assert [empty[field] for field in KPI_FIELDS] == [None] * 4


@pytest.mark.parametrize("query", ["", "?from=x&to=2024-01-01T00:00", "?from={0}&to={0}"])
def test_invalid_kpi_period(api: Api, query: str) -> None:
    assert api.get(f"/machines/{api.machine()}/kpis" + query.format(T9), 422)["error"] == "INVALID"
    api.get("/machines/9/kpis", 404)
