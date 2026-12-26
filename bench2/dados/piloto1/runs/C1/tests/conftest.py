from collections.abc import Iterator
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.main import create_app

ALL_WEEK = [{"weekday": day, "start": "08:00", "end": "17:00"} for day in range(7)]


class Api:
    """Cliente que confere o status e devolve o JSON."""

    def __init__(self, client: TestClient) -> None:
        self.client = client
        self.count = 0

    def get(self, path: str, status: int = 200) -> Any:
        response = self.client.get("/api" + path)
        assert response.status_code == status, response.text
        return response.json()

    def post(self, path: str, body: Any = None, status: int = 201, key: str = "") -> Any:
        headers = {"Idempotency-Key": key} if key else {}
        response = self.client.post("/api" + path, json=body, headers=headers)
        assert response.status_code == status, response.text
        return response.json()

    def fail(self, path: str, body: Any, status: int, code: str) -> None:
        assert self.post(path, body, status) == {"error": code}

    def product(self, kind: str = "made", unit_cost: int | None = None) -> int:
        self.count += 1
        body = {"sku": f"P{self.count}", "name": "Peça", "type": kind, "unit_cost": unit_cost}
        return int(self.post("/products", body)["id"])

    def raw(self, stock: int = 0, unit_cost: int = 100) -> int:
        product = self.product("raw", unit_cost)
        if stock:
            self.receive(product, "L1", stock)
        return product

    def receive(self, product: int, lot: str, quantity: int, at: str = "2025-01-01T08:00") -> int:
        body = {"product_id": product, "lot": lot, "quantity": quantity, "at": at}
        return int(self.post("/stock/receipts", body)["lot_id"])

    def machine(self, rate: int = 6000, shifts: Any = None) -> int:
        shifts = ALL_WEEK if shifts is None else shifts
        body = {"name": "Torno", "hourly_rate": rate, "shifts": shifts}
        return int(self.post("/machines", body)["id"])

    def made(self, components: dict[int, int], machines: list[int], setup: int = 10) -> int:
        product = self.product()
        items = [{"component_id": c, "quantity": q} for c, q in components.items()]
        self.post(f"/products/{product}/bom", {"items": items})
        steps = [
            {"machine_id": m, "setup_minutes": setup, "minutes_per_unit": 5} for m in machines
        ]
        self.post(f"/products/{product}/routing", {"steps": steps})
        return product

    def order(
        self, product: int, quantity: int, priority: int = 3, due: str = "2025-01-31T12:00"
    ) -> int:
        body = {"product_id": product, "quantity": quantity, "due": due, "priority": priority}
        return int(self.post("/orders", body)["id"])

    def released(self, product: int, quantity: int) -> int:
        order = self.order(product, quantity)
        self.post(f"/orders/{order}/release", status=200)
        return order

    def start(self, order: int, seq: int, at: str, operator: str = "Ana", **extra: Any) -> int:
        body = {"operator": operator, "at": at, **extra}
        return int(self.post(f"/orders/{order}/steps/{seq}/start", body)["id"])

    def finish(self, session: int, at: str, good: int, scrap: int = 0) -> Any:
        body = {"at": at, "good": good, "scrap": scrap}
        return self.post(f"/sessions/{session}/finish", body, 200)

    def run(self, order: int, seq: int, good: int, scrap: int = 0) -> int:
        session = self.start(order, seq, "2025-01-06T08:00")
        self.finish(session, "2025-01-06T09:00", good, scrap)
        return session

    def inspect(self, serial: str, result: str = "approved", status: int = 201) -> Any:
        body = {"result": result, "inspector": "Rui", "at": "2025-01-07T08:00"}
        return self.post(f"/serials/{serial}/inspections", body, status)


@pytest.fixture
def db_path(tmp_path: Path) -> str:
    return str(tmp_path / "sub" / "test.db")


@pytest.fixture
def api(db_path: str) -> Iterator[Api]:
    with TestClient(create_app(db_path)) as client:
        yield Api(client)
