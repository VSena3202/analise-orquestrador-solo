from typing import Any

import pytest
from fastapi.testclient import TestClient

HEADER = "sku;name;type;unit_cost"
URL = "/api/import/products"


def send(client: TestClient, *lines: str | bytes, end: bytes = b"\n") -> Any:
    encoded = [line.encode() if isinstance(line, str) else line for line in lines]
    return client.post(URL, content=end.join(encoded), headers={"Content-Type": "text/csv"})


def errors(*lines: tuple[int, str]) -> dict[str, Any]:
    return {"error": "INVALID_CSV", "lines": [{"line": n, "code": c} for n, c in lines]}


def test_import(client: TestClient) -> None:
    response = send(
        client,
        "\ufeff" + HEADER,
        '" a;""b "; Nome ;raw;1.234,56',
        "",
        "b;n;raw;12",
        "c;n;raw;0012,05",
        "d;n;made;",
        '"e";"n";"made";""',
        "",
        end=b"\r\n",
    )
    assert (response.status_code, response.json()) == (201, {"imported": 5})
    products = client.get("/api/products").json()
    assert [(p["sku"], p["unit_cost"]) for p in products] == [
        ('a;"b', 123456), ("b", 1200), ("c", 1205), ("d", None), ("e", None)
    ]
    assert products[0]["name"] == "Nome"


@pytest.mark.parametrize(
    "line",
    [
        "a;n;raw", "a;n;raw;1;", ";n;raw;1", "a; ;raw;1", "a;n; raw;1", "a;n;x;1", "a;n;raw;",
        "a;n;made;1", "a;n;raw; 1", "a;n;raw;1,5", "a;n;raw;1.5", "a;n;raw;1234.567",
        "a;n;raw;0.123", "a;n;raw;-1", "a;n;raw;١", "a;n;raw;" + "9" * 5000,
        "a;n;raw;92233720368547759", 'a";n;raw;1', '"a;n;raw;1', '"a"x;n;raw;1',
        ' "a";n;raw;1', b"a\xff;n;raw;1",
    ],
)
def test_invalid_line(client: TestClient, line: str | bytes) -> None:
    response = send(client, HEADER, "ok;n;raw;1", line)
    assert (response.status_code, response.json()) == (422, errors((3, "INVALID_FIELD")))
    assert client.get("/api/products").json() == []


@pytest.mark.parametrize("header", ["", " " + HEADER, "sku;name;type", '"sku";name;type;unit_cost'])
def test_wrong_header(client: TestClient, header: str) -> None:
    response = send(client, header, "bad")
    assert response.json() == errors((1, "INVALID_FIELD"))


def test_header_only_and_bom_only_at_start(client: TestClient) -> None:
    assert send(client, HEADER, "").json() == {"imported": 0}
    assert send(client, "\ufeff\ufeff" + HEADER).json() == errors((1, "INVALID_FIELD"))


def test_all_errors_and_duplicates(client: TestClient) -> None:
    assert send(client, HEADER, "Old;n;made;").status_code == 201
    response = send(
        client, HEADER, "OLD;n;made;", "x;;made;", "", "X;n;made;", "new;n;made;",
        "NEW;n;bad;", "new;n;made;",
    )
    assert response.status_code == 422
    assert response.json() == errors(
        (2, "DUPLICATE_SKU"), (3, "INVALID_FIELD"), (5, "DUPLICATE_SKU"),
        (7, "INVALID_FIELD"), (8, "DUPLICATE_SKU"),
    )
    assert len(client.get("/api/products").json()) == 1


def test_idempotent_import(client: TestClient) -> None:
    content = f"{HEADER}\na;n;made;\n".encode()
    first, again = (
        client.post(URL, content=content, headers={"Idempotency-Key": "k"}) for _ in range(2)
    )
    assert first.status_code == again.status_code == 201
    assert first.content == again.content
