from typing import Any

import pytest
from conftest import Api

VALID = {"sku": " Ab ", "name": " n ", "type": "raw", "unit_cost": 0}


def test_create_and_read(api: Api) -> None:
    created = api.post("/products", VALID)
    assert created == {"id": 1, "sku": "Ab", "name": "n", "type": "raw", "unit_cost": 0}
    assert api.get("/products") == [api.get("/products/1")] == [created]
    api.fails("/products", {**VALID, "sku": "aB"}, 409, "DUPLICATE_SKU")
    made = api.post("/products", {"sku": "c", "name": "n", "type": "made", "unit_cost": None})
    assert made["unit_cost"] is None


@pytest.mark.parametrize(
    "change",
    [
        {"sku": " "},
        {"name": 1},
        {"type": "x"},
        {"type": []},
        {"type": "made"},
        {"unit_cost": -1},
        {"unit_cost": None},
        {"unit_cost": True},
        {"unit_cost": 1.0},
        {"unit_cost": "1"},
    ],
)
def test_invalid_products(api: Api, change: dict[str, Any]) -> None:
    api.fails("/products", {**VALID, **change}, 422, "INVALID")


def test_bom_versions(api: Api) -> None:
    raw, product = api.raw(), api.made()
    path = f"/products/{product}/bom"
    api.get(path, 404)
    first = api.bom(product, {raw: 2})
    assert first == {"version": 1, "items": [{"component_id": raw, "quantity": 2}]}
    assert api.bom(product, {raw: 3})["version"] == 2
    assert api.get(path)["version"] == 2
    assert api.get(path + "?version=1") == first
    api.get(path + "?version=3", 404)
    api.get(path + "?version=x", 422)


def test_invalid_boms(api: Api) -> None:
    raw, product = api.raw(), api.made()
    line = {"component_id": raw, "quantity": 1}
    changed = [[{**line, "quantity": 0}], [{**line, "component_id": 9}]]
    bad: list[Any] = [[], [line, line], [1], *changed]
    for lines in bad:
        api.fails(f"/products/{product}/bom", {"items": lines}, 422, "INVALID")
    api.fails(f"/products/{raw}/bom", {"items": [line]}, 422, "INVALID")


def test_cycles_use_latest_versions(api: Api) -> None:
    raw, a, b, c = api.raw(), api.made(), api.made(), api.made()
    assert api.bom(a, {a: 1}, 409) == {"error": "BOM_CYCLE"}
    api.bom(a, {b: 1})
    api.bom(b, {c: 1, raw: 1})
    assert api.bom(c, {a: 1}, 409) == {"error": "BOM_CYCLE"}
    api.bom(a, {raw: 1})
    api.bom(c, {a: 1})


def test_explosion(api: Api) -> None:
    r1, r2 = api.raw(), api.raw()
    base = api.made({r1: 2})
    left, right = api.made({base: 3}), api.made({base: 1, r2: 5})
    top = api.made({right: 2, left: 1, r1: 1})
    path = f"/products/{top}/explosion"
    # base = 3 + 2 por unidade
    expected = [{"product_id": r1, "quantity": 110}, {"product_id": r2, "quantity": 100}]
    assert api.get(path + "?quantity=10") == {"materials": expected}
    own = {"materials": [{"product_id": r1, "quantity": 7}]}
    assert api.get(f"/products/{r1}/explosion?quantity=7") == own
    for query in ("", "?quantity=0", "?quantity=1.5"):
        assert api.get(path + query, 422) == {"error": "INVALID"}
    api.bom(base, {api.made(): 1})
    assert api.get(path + "?quantity=1", 409) == {"error": "BOM_MISSING"}


def test_explosion_of_shared_components_is_not_exponential(api: Api) -> None:
    raw = api.raw()
    previous = [api.made({raw: 1}), api.made({raw: 1})]
    for _ in range(40):
        bom = dict.fromkeys(previous, 1)
        previous = [api.made(bom), api.made(bom)]
    result = api.get(f"/products/{previous[0]}/explosion?quantity=1")
    assert result["materials"] == [{"product_id": raw, "quantity": 2**40}]
