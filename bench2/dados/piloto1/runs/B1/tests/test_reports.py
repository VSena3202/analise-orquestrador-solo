import pytest
from fastapi.testclient import TestClient

from app.core.db import write_tx
from tests.helpers import make_made, make_raw

URL = "/api/reports/orders.csv"
HEADER = "id;sku;quantity;status;good;scrap;due\n"


def test_empty_report(client: TestClient) -> None:
    response = client.get(URL)
    assert (response.status_code, response.text) == (200, HEADER)
    assert response.headers["content-type"] == "text/csv; charset=utf-8"


@pytest.mark.parametrize("status", ["", "x", "DONE"])
def test_unknown_status(client: TestClient, status: str) -> None:
    response = client.get(URL, params={"status": status})
    assert (response.status_code, response.json()) == (422, {"error": "INVALID"})


def test_report(client: TestClient, db_path: str) -> None:
    raw = make_raw(client)["id"]
    skus = ['=a;"b', "+c", "-d", "@e", "f=ç"]
    ids = [make_made(client, sku, [(raw, 1)])["id"] for sku in skus]
    with write_tx(db_path) as conn:
        conn.execute("INSERT INTO machines VALUES (1, 'm', 0)")
        for order, product in enumerate(ids, start=1):
            # Versão 2 tem três etapas, mas a ordem congelou a 1, com duas.
            for version, steps in ((1, 2), (2, 3)):
                conn.execute("INSERT INTO routing_versions VALUES (?, ?)", (product, version))
                conn.executemany(
                    "INSERT INTO routing_steps VALUES (?, ?, ?, 1, 0, 1)",
                    [(product, version, seq) for seq in range(1, steps + 1)],
                )
            status = "draft" if order > 1 else "in_progress"
            conn.execute(
                "INSERT INTO orders VALUES (?, ?, 9, '2026-01-02T03:04', 1, ?, 1, 1)",
                (order, product, status),
            )
        conn.executemany(
            "INSERT INTO sessions (order_id, seq, machine_id, operator, operator_key, rework,"
            " status, started_at, last_event_at, finished_at, worked_minutes, good, scrap)"
            " VALUES (1, ?, 1, 'o', 'o', 0, ?, 'a', 'a', 'a', 1, ?, ?)",
            [(1, "finished", 8, 1), (2, "finished", 3, 2), (2, "finished", 2, 0),
             (2, "reversed", 50, 50)],
        )
    first = '1;"\'=a;""b";9;in_progress;5;3;2026-01-02T03:04\n'
    rest = "".join(
        f"{order};{sku};9;draft;0;0;2026-01-02T03:04\n"
        for order, sku in enumerate(["'+c", "'-d", "'@e", "f=ç"], start=2)
    )
    assert client.get(URL).text == HEADER + first + rest
    assert client.get(URL, params={"status": "in_progress"}).text == HEADER + first
    assert client.get(URL, params={"status": "done"}).text == HEADER
