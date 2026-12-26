"""Fábricas via HTTP; cada uma afirma o status e devolve o JSON."""

from itertools import count
from typing import Any

from fastapi.testclient import TestClient

_sequence = count(1)
_WEEKDAYS = [{"weekday": day, "start": "08:00", "end": "17:00"} for day in range(5)]


def _post(client: TestClient, url: str, body: dict[str, Any]) -> dict[str, Any]:
    response = client.post(url, json=body)
    assert response.status_code == 201, (url, response.status_code, response.text)
    data: dict[str, Any] = response.json()
    return data


def make_raw(client: TestClient, sku: str | None = None, cost: int = 100) -> dict[str, Any]:
    sku = sku or f"RAW-{next(_sequence)}"
    body = {"sku": sku, "name": sku, "type": "raw", "unit_cost": cost}
    return _post(client, "/api/products", body)


def add_bom(
    client: TestClient, product_id: int, components: list[tuple[int, int]]
) -> dict[str, Any]:
    items = [{"component_id": item, "quantity": quantity} for item, quantity in components]
    return _post(client, f"/api/products/{product_id}/bom", {"items": items})


def make_made(
    client: TestClient,
    sku: str | None = None,
    components: list[tuple[int, int]] | None = None,
) -> dict[str, Any]:
    """Devolve o produto; com components, cria também a estrutura."""
    sku = sku or f"MADE-{next(_sequence)}"
    product = _post(client, "/api/products", {"sku": sku, "name": sku, "type": "made"})
    if components is not None:
        add_bom(client, product["id"], components)
    return product


def make_machine(
    client: TestClient, rate: int = 6000, shifts: list[dict[str, Any]] | None = None
) -> dict[str, Any]:
    body = {
        "name": f"M-{next(_sequence)}",
        "hourly_rate": rate,
        "shifts": _WEEKDAYS if shifts is None else shifts,
    }
    return _post(client, "/api/machines", body)


def add_routing(
    client: TestClient, product_id: int, steps: list[tuple[int, int, int]]
) -> dict[str, Any]:
    """steps: (machine_id, setup_minutes, minutes_per_unit)."""
    body = {
        "steps": [
            {"machine_id": machine, "setup_minutes": setup, "minutes_per_unit": per_unit}
            for machine, setup, per_unit in steps
        ]
    }
    return _post(client, f"/api/products/{product_id}/routing", body)


def receive(
    client: TestClient,
    product_id: int,
    qty: int,
    lot: str | None = None,
    at: str = "2026-01-05T08:00",
    cost: int | None = None,
) -> dict[str, Any]:
    body: dict[str, Any] = {
        "product_id": product_id,
        "lot": lot or f"L-{next(_sequence)}",
        "quantity": qty,
        "at": at,
    }
    if cost is not None:
        body["unit_cost"] = cost
    return _post(client, "/api/stock/receipts", body)


def make_order(
    client: TestClient,
    product_id: int,
    quantity: int = 1,
    due: str = "2026-12-31T17:00",
    priority: int = 3,
) -> dict[str, Any]:
    body = {"product_id": product_id, "quantity": quantity, "due": due, "priority": priority}
    return _post(client, "/api/orders", body)
