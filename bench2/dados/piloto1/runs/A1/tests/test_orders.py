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
        [shift(0, "08:00", "24:00")],
        [shift(0, "08:00", "08:00")],
        [shift(0, "08:00", 9)],
        [shift(0, "08:00", "12:00"), shift(0, "11:59", "13:00")],
        [shift(0, "22:00", "06:00"), shift(1, "05:00", "07:00")],
        [shift(6, "22:00", "06:00"), shift(0, "05:59", "07:00")],
    ],
)
def test_invalid_shifts(api: Api, shifts: Any) -> None:
    api.fails("/machines", {"name": "m", "hourly_rate": 0, "shifts": shifts}, 422, "INVALID")


def test_adjacent_shifts_are_valid(api: Api) -> None:
    shifts = [shift(6, "22:00", "06:00"), shift(0, "06:00", "14:00"), shift(5, "20:00", "00:00")]
    body = {"name": "m", "hourly_rate": 0, "shifts": shifts}
    assert api.post("/machines", body) == {"id": 1, **body}


def test_routing(api: Api) -> None:
    machine, product = api.machine(), api.made()
    step = {"machine_id": machine, "setup_minutes": 0, "minutes_per_unit": 1}
    expected = {"version": 1, "steps": [{"seq": 1, **step}, {"seq": 2, **step}]}
    path = f"/products/{product}/routing"
    assert api.post(path, {"steps": [step, step]}) == expected
    bad: list[Any] = [
        [],
        [{**step, "machine_id": 9}],
        [{**step, "setup_minutes": -1}],
        [{**step, "minutes_per_unit": 0}],
    ]
    for steps in bad:
        api.fails(path, {"steps": steps}, 422, "INVALID")
    api.fails(f"/products/{api.raw()}/routing", {"steps": [step]}, 422, "INVALID")


def test_order_validation(api: Api) -> None:
    raw, product = api.raw(), api.made()
    body = {"product_id": product, "quantity": 1, "due": "2024-01-01T00:00", "priority": 1}
    for change in ({"priority": 6}, {"priority": 0}, {"quantity": 0}, {"due": "x"}):
        api.fails("/orders", {**body, **change}, 422, "INVALID")
    api.fails("/orders", {**body, "product_id": raw}, 422, "INVALID")
    api.fails("/orders", body, 409, "BOM_MISSING")
    api.bom(product, {raw: 1})
    api.fails("/orders", body, 409, "ROUTING_MISSING")


def test_order_freezes_versions(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    product = api.made({raw: 2}, [(machine, 5, 3)])
    api.receive(raw, 100)
    order = api.order(product, 10, release=False)
    api.bom(product, {raw: 9})
    api.routing(product, [(machine, 0, 1), (machine, 0, 1)])
    api.post(f"/orders/{order}/release", status=200)
    view = api.get(f"/orders/{order}")
    assert view == {
        "id": order,
        "product_id": product,
        "quantity": 10,
        "due": "2024-02-01T00:00",
        "priority": 3,
        "status": "released",
        "bom_version": 1,
        "routing_version": 1,
        "good": 0,
        "scrap": 0,
        "steps": [
            {
                "seq": 1,
                "machine_id": machine,
                "setup_minutes": 5,
                "minutes_per_unit": 3,
                "good": 0,
                "scrap": 0,
                "status": "pending",
            }
        ],
        "reservations": [{"lot_id": 1, "product_id": raw, "quantity": 20}],
    }
    assert api.get("/orders") == [view]


def test_release_is_fifo_and_all_or_nothing(api: Api) -> None:
    first, second = api.raw(), api.raw()
    product = api.made({second: 1, first: 1}, [(api.machine(), 0, 1)])
    newer = api.receive(first, 5, "2024-01-02T00:00")["lot_id"]
    older = api.receive(first, 5, "2024-01-01T00:00")["lot_id"]
    blocked = api.receive(first, 5, "2023-01-01T00:00")["lot_id"]
    api.post(f"/lots/{blocked}/block", status=200)
    other = api.receive(second, 11)["lot_id"]

    order = api.order(product, 11, release=False)
    api.fails(f"/orders/{order}/release", None, 409, "INSUFFICIENT_STOCK")
    assert api.get(f"/stock/{second}")["reserved"] == 0
    assert api.get(f"/orders/{order}")["status"] == "draft"

    order = api.order(product, 7)
    lots = [(r["lot_id"], r["quantity"]) for r in api.get(f"/orders/{order}")["reservations"]]
    assert lots == [(older, 5), (newer, 2), (other, 7)]
    api.fails(f"/orders/{order}/release", None, 409, "INVALID_STATE")
    cancelled = api.post(f"/orders/{order}/cancel", status=200)
    assert (cancelled["status"], cancelled["reservations"]) == ("cancelled", [])
    assert api.get(f"/stock/{first}")["reserved"] == 0
    api.fails(f"/orders/{order}/cancel", None, 409, "INVALID_STATE")
