from conftest import Api


def test_quality_flow(api: Api) -> None:
    product = api.made({api.raw(5): 1}, [api.machine()])
    order = api.released(product, 2)
    api.run(order, 1, 2)
    lot = api.get(f"/stock/{product}")["lots"][0]
    # 2 * 100 de material + 60 min a 6000/h = 6200; por peça, 3100
    assert lot == {
        "lot_id": lot["lot_id"], "product_id": product, "lot": f"OP-{order}", "on_hand": 2,
        "reserved": 0, "blocked": True, "unit_cost": 3100,
    }  # fmt: skip
    s1, s2 = f"OP-{order}-0001", f"OP-{order}-0002"
    unblock = f"/lots/{lot['lot_id']}/unblock"
    api.inspect(s1)
    api.fail(unblock, None, 409, "QUALITY_PENDING")
    api.inspect(s2, "rejected")
    api.fail(unblock, None, 409, "QUALITY_PENDING")
    created = api.inspect(s2)
    view = api.get(f"/serials/{s2}")
    assert view["status"] == "approved"
    assert [i["result"] for i in view["inspections"]] == ["rejected", "approved"]
    assert view["inspections"][1] == created
    assert api.get(f"/stock/{product}")["available"] == 2

    parent = api.released(api.made({product: 1}, [api.machine()]), 1)
    assert api.inspect(s1, "rejected", 409) == {"error": "LOT_RESERVED"}
    assert len(api.get(f"/serials/{s1}")["inspections"]) == 1
    api.post(f"/orders/{parent}/cancel", None, 200)
    api.inspect(s1, "rejected")
    assert api.get(f"/stock/{product}")["available"] == 0
    api.inspect(s1, "talvez", 422)
    for bad in ("OP-1-1", "OP-1-0003", "OP-1-0000", "OP-1-00001", "OP-9-0001", "x"):
        api.get(f"/serials/{bad}", 404)


def test_traceability(api: Api) -> None:
    raw, machine = api.raw(100), api.machine()
    sub = api.made({raw: 2}, [machine])
    sub_order = api.released(sub, 3)
    api.run(sub_order, 1, 3)
    for piece in (1, 2, 3):
        api.inspect(f"OP-{sub_order}-000{piece}")
    top_order = api.released(api.made({sub: 1, raw: 1}, [machine]), 2)
    assert api.get("/lots/1/where-used")["serials"] == [
        f"OP-{sub_order}-000{piece}" for piece in (1, 2, 3)
    ]
    api.run(top_order, 1, 2)
    sub_lot = api.get(f"/stock/{sub}")["lots"][0]["lot_id"]
    bought = {"product_id": raw, "lot_id": 1, "lot": "L1", "order_id": None, "materials": []}
    assert api.get(f"/trace/OP-{top_order}-0002") == {
        "serial": f"OP-{top_order}-0002",
        "order_id": top_order,
        "materials": [
            {**bought, "quantity": 2},
            {
                "product_id": sub, "lot_id": sub_lot, "lot": f"OP-{sub_order}", "quantity": 2,
                "order_id": sub_order, "materials": [{**bought, "quantity": 6}],
            },
        ],
    }  # fmt: skip
    tops = [f"OP-{top_order}-0001", f"OP-{top_order}-0002"]
    assert api.get(f"/lots/{sub_lot}/where-used") == {"serials": tops}
    assert len(api.get("/lots/1/where-used")["serials"]) == 5
    api.get("/lots/99/where-used", 404)
    api.get("/trace/OP-99-0001", 404)


def test_cost_rounds_only_the_sum(api: Api) -> None:
    product = api.made({api.raw(5, unit_cost=1): 1}, [api.machine(rate=30)])
    order = api.released(product, 2)
    assert api.get(f"/orders/{order}/cost", 409) == {"error": "INVALID_STATE"}
    for minute in range(2):  # 0,5 centavo cada; a soma é 1
        session = api.start(order, 1, f"2025-01-06T08:0{minute}")
        api.finish(session, f"2025-01-06T08:0{minute + 1}", 1)
    assert api.get(f"/orders/{order}/cost") == {
        "material_cost": 2, "machine_cost": 1, "total_cost": 3, "unit_cost": 2,
    }  # fmt: skip


def test_kpis(api: Api) -> None:
    machine = api.machine()  # 540 minutos por dia
    order = api.released(api.made({api.raw(50): 1}, [machine, api.machine()]), 50)
    session = api.start(order, 1, "2025-01-05T23:00")
    api.post(f"/sessions/{session}/pause", {"at": "2025-01-06T01:00", "reason": "x"}, 200)
    api.post(f"/sessions/{session}/resume", {"at": "2025-01-06T08:00"}, 200)
    api.finish(session, "2025-01-06T09:00", 20, 4)
    rework = api.start(order, 1, "2025-01-06T10:00", rework=True)
    api.finish(rework, "2025-01-06T10:30", 0)
    ignored = api.start(order, 1, "2025-01-06T11:00")
    api.finish(ignored, "2025-01-06T12:00", 5)
    api.post(f"/sessions/{ignored}/reverse", {"reason": "x"}, 200)
    api.start(order, 1, "2025-01-06T13:00")
    kpis = f"/machines/{machine}/kpis"
    assert api.get(f"{kpis}?from=2025-01-06T00:00&to=2025-01-07T00:00") == {
        "planned_minutes": 540, "worked_minutes": 150, "rework_minutes": 30, "good": 20,
        "scrap": 4, "availability": 0.2778, "performance": 1.0, "quality": 0.8333, "oee": 0.2315,
    }  # fmt: skip
    empty = api.get(f"{kpis}?from=2025-01-05T00:00&to=2025-01-05T01:00")
    assert empty["planned_minutes"] == 0
    assert [empty[k] for k in ("availability", "performance", "quality", "oee")] == [None] * 4
    before = api.get(f"{kpis}?from=2025-01-05T00:00&to=2025-01-06T00:00")
    assert (before["worked_minutes"], before["good"]) == (60, 0)
    api.get(f"{kpis}?from=2025-01-06T00:00&to=2025-01-06T00:00", 422)
    api.get(kpis, 422)
    api.get("/machines/99/kpis", 404)
