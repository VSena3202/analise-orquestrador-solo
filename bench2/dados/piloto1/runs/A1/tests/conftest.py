from collections.abc import Iterator
from itertools import count
from pathlib import Path
from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.main import create_app

JAN_1 = "2024-01-01T08:00"
ALL_DAY = [{"weekday": day, "start": "08:00", "end": "17:00"} for day in range(5)]


class Api:
    """Cliente com atalhos para montar cenários."""

    def __init__(self, client: TestClient) -> None:
        self.client = client
        self._numbers = count(1)

    def get(self, path: str, status: int = 200) -> Any:
        response = self.client.get("/api" + path)
        assert response.status_code == status, response.text
        return response.json()

    def post(self, path: str, body: Any = None, status: int = 201) -> Any:
        response = self.client.post("/api" + path, json=body)
        assert response.status_code == status, response.text
        return response.json()

    def fails(self, path: str, body: Any, status: int, code: str) -> None:
        assert self.post(path, body, status) == {"error": code}

    def raw(self, cost: int = 100) -> int:
        body = {"sku": f"R{next(self._numbers)}", "name": "mp", "type": "raw", "unit_cost": cost}
        return int(self.post("/products", body)["id"])

    def made(self, bom: dict[int, int] | None = None, steps: Any = None) -> int:
        body = {"sku": f"M{next(self._numbers)}", "name": "pa", "type": "made"}
        product = int(self.post("/products", body)["id"])
        if bom:
            self.bom(product, bom)
        if steps:
            self.routing(product, steps)
        return product

    def bom(self, product: int, bom: dict[int, int], status: int = 201) -> Any:
        lines = [{"component_id": key, "quantity": value} for key, value in bom.items()]
        return self.post(f"/products/{product}/bom", {"items": lines}, status)

    def routing(self, product: int, steps: list[tuple[int, int, int]]) -> Any:
        fields = ("machine_id", "setup_minutes", "minutes_per_unit")
        body = {"steps": [dict(zip(fields, step, strict=True)) for step in steps]}
        return self.post(f"/products/{product}/routing", body)

    def machine(self, rate: int = 6000, shifts: Any = None) -> int:
        body = {"name": "m", "hourly_rate": rate, "shifts": ALL_DAY if shifts is None else shifts}
        return int(self.post("/machines", body)["id"])

    def receive(self, product: int, quantity: int, at: str = JAN_1, **more: Any) -> Any:
        body = {"product_id": product, "lot": f"L{next(self._numbers)}", "quantity": quantity}
        return self.post("/stock/receipts", {**body, "at": at, **more})

    def order(self, product: int, quantity: int, release: bool = True, **more: Any) -> int:
        body = {"product_id": product, "quantity": quantity, "due": "2024-02-01T00:00"}
        order = int(self.post("/orders", {**body, "priority": 3, **more})["id"])
        if release:
            self.post(f"/orders/{order}/release", status=200)
        return order

    def start(self, order: int, seq: int, operator: str, at: str, rework: bool = False) -> int:
        body = {"operator": operator, "at": at, "rework": rework}
        return int(self.post(f"/orders/{order}/steps/{seq}/start", body)["id"])

    def finish(self, session: int, at: str, good: int, scrap: int = 0) -> Any:
        body = {"at": at, "good": good, "scrap": scrap}
        return self.post(f"/sessions/{session}/finish", body, 200)

    def work(self, order: int, seq: int, good: int, scrap: int = 0) -> int:
        """Sessão de uma hora."""
        session = self.start(order, seq, "ana", "2024-01-02T08:00")
        self.finish(session, "2024-01-02T09:00", good, scrap)
        return session


@pytest.fixture
def db_path(tmp_path: Path) -> str:
    return str(tmp_path / "sub" / "test.db")


@pytest.fixture
def api(db_path: str) -> Iterator[Api]:
    with TestClient(create_app(db_path)) as client:
        yield Api(client)
