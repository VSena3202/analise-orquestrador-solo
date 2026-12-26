from fastapi.testclient import TestClient

from app import app


def test_cycle(tmp_path, monkeypatch):
    monkeypatch.setenv("DB_PATH", str(tmp_path / "state"))
    c = TestClient(app)
    t = "2026-01-05T08:00"
    end = "2026-01-05T09:00"

    def post(url, **data):
        r = c.post("/api/" + url, json=data)
        assert r.is_success, r.text
        return r.json()

    def get(url):
        r = c.get("/api/" + url)
        assert r.is_success
        return r.json()

    assert c.post(
        "/api/import/products", content="sku;name;type;unit_cost\na;a;raw;1,20"
    ).json() == {"imported": 1}
    assert get("products")[0]["unit_cost"] == 120
    post("products", sku="=b", name="b", type="made")
    post("products/2/bom", items=[dict(component_id=1, quantity=1)])
    assert get("products/2/explosion?quantity=2")["materials"][0]["quantity"] == 2
    post(
        "machines",
        name="press",
        hourly_rate=60,
        shifts=[dict(weekday=0, start="08:00", end="09:00")],
    )
    post("products/2/routing", steps=[dict(machine_id=1, setup_minutes=0, minutes_per_unit=10)])
    post("stock/receipts", product_id=1, lot="in", quantity=5, at=t)
    post("stock/adjustments", lot_id=1, delta=-1, reason="a")
    post("lots/1/block")
    post("lots/1/unblock")
    for _ in range(2):
        post("orders", product_id=2, quantity=1, due=end, priority=2)
    post("orders/2/cancel")
    assert post("schedule", **{"from": t, "order_ids": [1]})["late"] == []
    post("orders/1/release")
    assert get("stock/1")["reserved"] == 1
    for j in [1, 2]:
        post("orders/1/steps/1/start", operator="a", at=t)
        post(f"sessions/{j}/pause", at=t, reason="b")
        post(f"sessions/{j}/resume", at=t)
        post(f"sessions/{j}/finish", at=end, good=j - 1, scrap=0)
        if j == 1:
            post("sessions/1/reverse", reason="b")
    assert get("orders/1")["status"] == "done"
    assert get("orders/1/cost")["total_cost"] == 180
    assert get(f"machines/1/kpis?from={t}&to={end}")["worked_minutes"] == 60
    post("serials/OP-1-0001/inspections", result="approved", inspector="aa", at=end)
    assert get("serials/OP-1-0001")["status"] == "approved"
    assert get("trace/OP-1-0001")["materials"][0]["lot"] == "in"
    assert get("lots/1/where-used")["serials"] == ["OP-1-0001"]
    assert "'=b" in c.get("/api/reports/orders.csv").text
