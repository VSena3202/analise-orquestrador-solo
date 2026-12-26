from typing import Any

import pytest
from fastapi.testclient import TestClient

from app.core.db import write_tx
from tests.helpers import add_bom, make_made, make_raw

NOT_FOUND = {"error": "NOT_FOUND"}
INVALID = {"error": "INVALID"}


def check(response: Any, status: int, body: Any) -> None:
    assert (response.status_code, response.json()) == (status, body)


def test_create_list_and_get(client: TestClient) -> None:
    body = {"sku": " Ab ", "name": " n ", "type": "raw", "unit_cost": 0, "extra": 1}
    created = client.post("/api/products", json=body)
    expected = {"id": 1, "sku": "Ab", "name": "n", "type": "raw", "unit_cost": 0}
    check(created, 201, expected)
    made = make_made(client)
    assert made["unit_cost"] is None
    check(client.get("/api/products/1"), 200, expected)
    check(client.get("/api/products"), 200, [expected, made])
    check(client.post("/api/products", json=body | {"sku": "aB"}), 409,
          {"error": "DUPLICATE_SKU"})
    for url in ("/api/products/99", "/api/products/x"):
        check(client.get(url), 404, NOT_FOUND)


@pytest.mark.parametrize(
    "change",
    [{"sku": " "}, {"name": 1}, {"type": "other"}, {"unit_cost": None}, {"unit_cost": -1},
     {"unit_cost": 1.0}, {"unit_cost": True}, {"type": "made"}],
)
def test_invalid_product(client: TestClient, change: dict[str, Any]) -> None:
    body = {"sku": "a", "name": "n", "type": "raw", "unit_cost": 1} | change
    check(client.post("/api/products", json=body), 422, INVALID)


def test_bom_versions(client: TestClient) -> None:
    first, second = make_raw(client)["id"], make_raw(client)["id"]
    made = make_made(client)["id"]
    url = f"/api/products/{made}/bom"
    check(client.get(url), 404, NOT_FOUND)
    one = add_bom(client, made, [(second, 2), (first, 1)])
    two = add_bom(client, made, [(first, 3)])
    assert (one["version"], two["version"]) == (1, 2)
    assert [item["component_id"] for item in one["items"]] == [second, first]
    check(client.get(url), 200, two)
    check(client.get(f"{url}?version=1"), 200, one)
    for version in ("0", "3", "-1", "9" * 30):
        check(client.get(f"{url}?version={version}"), 404, NOT_FOUND)
    check(client.get(f"{url}?version=1.0"), 422, INVALID)
    check(client.get("/api/products/99/bom?version=x"), 404, NOT_FOUND)


def test_bom_errors_and_order(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    child = make_made(client, components=[(raw, 1)])["id"]
    parent = make_made(client, components=[(child, 1)])["id"]
    item = {"component_id": raw, "quantity": 1}
    bad: list[Any] = [
        [], [item, item], [item | {"quantity": 0}], [item | {"component_id": 99}],
        [{"component_id": child, "quantity": 1}, item | {"component_id": 99}], None,
    ]
    for items in bad:
        check(client.post(f"/api/products/{child}/bom", json={"items": items}), 422, INVALID)
    check(client.post(f"/api/products/{raw}/bom", json={"items": [item]}), 422, INVALID)
    check(client.post("/api/products/99/bom", content=b"{"), 404, NOT_FOUND)
    for component in (child, parent):
        response = client.post(
            f"/api/products/{child}/bom",
            json={"items": [{"component_id": component, "quantity": 1}]},
        )
        check(response, 409, {"error": "BOM_CYCLE"})
    assert client.get(f"/api/products/{child}/bom").json()["version"] == 1


def test_cycle_considers_only_latest_version(client: TestClient) -> None:
    raw = make_raw(client)["id"]
    first = make_made(client, components=[(raw, 1)])["id"]
    second = make_made(client, components=[(first, 1)])["id"]
    add_bom(client, second, [(raw, 1)])
    assert add_bom(client, first, [(second, 1)])["version"] == 2


def test_explosion(client: TestClient) -> None:
    low, high = make_raw(client)["id"], make_raw(client)["id"]
    sub = make_made(client, components=[(high, 2), (low, 1)])["id"]
    top = make_made(client, components=[(sub, 3), (low, 5)])["id"]
    check(client.get(f"/api/products/{top}/explosion?quantity=2"), 200, {"materials": [
        {"product_id": low, "quantity": 16}, {"product_id": high, "quantity": 12}]})
    check(client.get(f"/api/products/{low}/explosion?quantity=7"), 200,
          {"materials": [{"product_id": low, "quantity": 7}]})
    for query in ("", "?quantity=0", "?quantity=1.5"):
        check(client.get(f"/api/products/{top}/explosion{query}"), 422, INVALID)
    check(client.get("/api/products/99/explosion"), 404, NOT_FOUND)
    empty = make_made(client)["id"]
    outer = make_made(client, components=[(empty, 1)])["id"]
    for product in (empty, outer):
        check(client.get(f"/api/products/{product}/explosion?quantity=1"), 409,
              {"error": "BOM_MISSING"})


def _seed_layers(db_path: str, depth: int, width: int, quantity: int) -> int:
    """Cada nível usa todos os produtos do nível anterior; devolve um produto do topo."""
    with write_tx(db_path) as conn:
        below: list[int] = []
        for level in range(depth):
            layer = []
            for position in range(width):
                sku = f"{level}-{position}"
                kind, cost = ("made", None) if below else ("raw", 1)
                product = conn.execute(
                    "INSERT INTO products (sku, sku_key, name, type, unit_cost)"
                    " VALUES (?, ?, 'n', ?, ?)",
                    (sku, sku, kind, cost),
                ).lastrowid
                assert product is not None
                layer.append(product)
                if below:
                    conn.execute("INSERT INTO bom_versions VALUES (?, 1)", (product,))
                    conn.executemany(
                        "INSERT INTO bom_items VALUES (?, 1, ?, ?, ?)",
                        [(product, index, item, quantity) for index, item in enumerate(below)],
                    )
            below = layer
        return below[0]


def test_explosion_deep_chain(client: TestClient, db_path: str) -> None:
    top = _seed_layers(db_path, 2000, 1, 1)
    response = client.get(f"/api/products/{top}/explosion?quantity=3")
    check(response, 200, {"materials": [{"product_id": 1, "quantity": 3}]})
    response = client.post(
        "/api/products/2/bom", json={"items": [{"component_id": top, "quantity": 1}]}
    )
    check(response, 409, {"error": "BOM_CYCLE"})


def test_explosion_deep_diamonds(client: TestClient, db_path: str) -> None:
    top = _seed_layers(db_path, 80, 2, 1)
    materials = client.get(f"/api/products/{top}/explosion?quantity=1").json()["materials"]
    assert [item["quantity"] for item in materials] == [2**78, 2**78]


def test_explosion_unprintable_quantity(client: TestClient, db_path: str) -> None:
    top = _seed_layers(db_path, 250, 1, 2**62)
    check(client.get(f"/api/products/{top}/explosion?quantity=1"), 422, INVALID)
