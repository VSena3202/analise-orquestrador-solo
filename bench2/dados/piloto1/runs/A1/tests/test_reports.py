from typing import Any

import pytest
from conftest import Api

from app.reports import parse_money

HEADER = "sku;name;type;unit_cost\n"


def load(api: Api, text: str | bytes, status: int = 201) -> Any:
    content = text.encode() if isinstance(text, str) else text
    headers = {"Content-Type": "text/csv"}
    response = api.client.post("/api/import/products", content=content, headers=headers)
    assert response.status_code == status, response.text
    return response.json()


def test_import(api: Api) -> None:
    rows = ["sku;name;type;unit_cost", ' A ;"Chapa; ""fina""";raw;1.234,56', "", "B;Mesa;made;", ""]
    text = "\ufeff" + "\r\n".join(rows)
    assert load(api, text) == {"imported": 2}
    first, second = api.get("/products")
    assert (first["sku"], first["name"], first["unit_cost"]) == ("A", 'Chapa; "fina"', 123456)
    assert (second["type"], second["unit_cost"]) == ("made", None)
    assert load(api, HEADER) == {"imported": 0}


def test_import_reports_every_line_and_changes_nothing(api: Api) -> None:
    load(api, HEADER + "old;x;raw;1")
    lines = [
        b"new;x;raw;1",
        b"",
        b"OLD;x;raw;1",
        b"NEW;x;raw;1",
        b"new;x;raw;1,5",
        b"a;x;raw",
        b"b;x;made;1",
        b"c; ;raw;1",
        b"d;\xff;raw;1",
        b'e;"x;raw;1',
        b'f;"x"y;raw;1',
        b"g;x\ry;raw;1",
        b"h;x;RAW;1",
    ]
    result = load(api, HEADER.encode() + b"\n".join(lines), 422)
    duplicated = [{"line": n, "code": "DUPLICATE_SKU"} for n in (4, 5)]
    invalid = [{"line": n, "code": "INVALID_FIELD"} for n in range(6, 15)]
    assert result == {"error": "INVALID_CSV", "lines": duplicated + invalid}
    assert len(api.get("/products")) == 1


@pytest.mark.parametrize("text", ["", "sku;name;type\nA", "\n" + HEADER, '"sku'])
def test_wrong_header(api: Api, text: str) -> None:
    expected = {"error": "INVALID_CSV", "lines": [{"line": 1, "code": "INVALID_FIELD"}]}
    assert load(api, text, 422) == expected


@pytest.mark.parametrize(
    ("text", "cents"),
    [("12", 1200), ("12,50", 1250), ("1234,56", 123456), ("1.234.567", 123456700), ("0", 0)],
)
def test_money(text: str, cents: int) -> None:
    assert parse_money(text) == cents


@pytest.mark.parametrize(
    "text",
    ["", "-1", "1,5", "1,500", "1.23", "1234.567", "12.50", ",50", " 1", "0.123", "٣", "9" * 25]
)
def test_wrong_money(text: str) -> None:
    with pytest.raises(ValueError):
        parse_money(text)


def test_orders_report(api: Api) -> None:
    raw, machine = api.raw(), api.machine()
    for sku in ("=1;2", 'a"b', "@x"):
        product = api.post("/products", {"sku": sku, "name": "n", "type": "made"})["id"]
        api.bom(product, {raw: 1})
        api.routing(product, [(machine, 0, 1)])
        api.order(product, 5, release=False)
    api.post("/orders/3/cancel", status=200)
    response = api.client.get("/api/reports/orders.csv")
    assert response.headers["content-type"] == "text/csv; charset=utf-8"
    header = "id;sku;quantity;status;good;scrap;due\n"
    last = "3;'@x;5;cancelled;0;0;2024-02-01T00:00\n"
    assert response.text == (
        header
        + "1;\"'=1;2\";5;draft;0;0;2024-02-01T00:00\n"
        + '2;"a""b";5;draft;0;0;2024-02-01T00:00\n'
        + last
    )
    filtered = api.client.get("/api/reports/orders.csv?status=cancelled")
    assert filtered.text == header + last
    assert api.get("/reports/orders.csv?status=x", 422) == {"error": "INVALID"}
