from typing import Any

import pytest
from conftest import Api

HEADER = "sku;name;type;unit_cost\n"


def send(api: Api, content: str | bytes, key: str = "") -> tuple[int, Any]:
    raw = content.encode() if isinstance(content, str) else content
    headers = {"Content-Type": "text/csv"} | ({"Idempotency-Key": key} if key else {})
    response = api.client.post("/api/import/products", content=raw, headers=headers)
    return response.status_code, response.json()


def test_import(api: Api) -> None:
    content = (
        "\ufeff" + HEADER + 'A;"Aço ""1;2""";raw;1.234,56\n\n B ;b;made;\nC;c;raw;12\nD;d;raw;0,05'
    ).replace("\n", "\r\n")
    for _ in range(2):
        assert send(api, content, "k") == (201, {"imported": 4})
    products = api.get("/products")
    assert [p["unit_cost"] for p in products] == [123456, None, 1200, 5]
    assert (products[0]["name"], products[1]["sku"]) == ('Aço "1;2"', "B")
    assert send(api, HEADER) == (201, {"imported": 0})


def test_import_errors(api: Api) -> None:
    api.post("/products", {"sku": "Old", "name": "x", "type": "made"})
    content = HEADER + "OLD;x;made;\n\nN;x;raw;1\nn;x;raw;1\nold;;made;\nQ;x;raw;1;2\nZ;x;raw;\n"
    status, body = send(api, content.encode() + b"\xff;x;made;\n")
    assert (status, body["error"]) == (422, "INVALID_CSV")
    assert [(e["line"], e["code"]) for e in body["lines"]] == [
        (2, "DUPLICATE_SKU"), (5, "DUPLICATE_SKU"), (6, "INVALID_FIELD"), (7, "INVALID_FIELD"),
        (8, "INVALID_FIELD"), (9, "INVALID_FIELD"),
    ]  # fmt: skip
    assert len(api.get("/products")) == 1
    for bad in ("", "sku,name,type,unit_cost\nA;a;x;1"):
        error = {"error": "INVALID_CSV", "lines": [{"line": 1, "code": "INVALID_FIELD"}]}
        assert send(api, bad) == (422, error)


@pytest.mark.parametrize(
    "line",
    [
        *(
            f"A;a;raw;{cost}"
            for cost in ("1,5", "1,555", "12.34", "1.23,00", "0.123", "-1", "1 ", "12.50", "9" * 25)
        ),
        "A;a;made;0",
        'A;"a;raw;1',
        'A;"a"b;raw;1',
        'A;a"b;raw;1',
    ],
)
def test_import_invalid_field(api: Api, line: str) -> None:
    assert send(api, HEADER + line)[1]["lines"] == [{"line": 2, "code": "INVALID_FIELD"}]


def test_orders_report(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    for sku in ("=1+1", 'a;"b'):
        made = api.post("/products", {"sku": sku, "name": "x", "type": "made"})["id"]
        api.post(f"/products/{made}/bom", {"items": [{"component_id": raw, "quantity": 1}]})
        step = {"machine_id": machine, "setup_minutes": 0, "minutes_per_unit": 1}
        api.post(f"/products/{made}/routing", {"steps": [step]})
        api.order(made, 3)
    api.post("/orders/2/cancel", None, 200)
    response = api.client.get("/api/reports/orders.csv")
    assert response.headers["content-type"] == "text/csv; charset=utf-8"
    assert response.text == (
        "id;sku;quantity;status;good;scrap;due\n"
        "1;'=1+1;3;draft;0;0;2025-01-31T12:00\n"
        '2;"a;""b";3;cancelled;0;0;2025-01-31T12:00\n'
    )
    assert api.client.get("/api/reports/orders.csv?status=draft").text.count("\n") == 2
    api.get("/reports/orders.csv?status=x", 422)
