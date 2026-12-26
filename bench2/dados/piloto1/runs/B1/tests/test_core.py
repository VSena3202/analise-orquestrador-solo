from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from typing import Any

import pytest
from fastapi import Response
from fastapi.testclient import TestClient

from app.core import validation as v
from app.core.db import init_db, read_tx
from app.core.errors import ApiError, conflict, not_found
from app.core.money import round_half_up
from app.core.timeutil import from_minutes, to_minutes
from app.core.web import ApiRouter, Ctx
from app.main import create_app

api = ApiRouter()
URL = "/api/_test/items/1"


@api.post("/api/_test/items/{id}", status=201)
def create_item(ctx: Ctx) -> Any:
    """Exercita 404 -> 422 -> 409 gravando uma máquina antes de decidir."""
    if ctx.path_id("id") != 1:
        raise not_found()
    body = ctx.body()
    rate = v.get_int(body, "rate", minimum=0)
    new_id = ctx.conn.execute(
        "INSERT INTO machines (name, hourly_rate) VALUES ('t', ?)", (rate,)
    ).lastrowid
    if body.get("fail"):
        raise conflict("BUSY")
    if body.get("crash"):
        raise RuntimeError("boom")
    if body.get("big"):
        ctx.conn.execute("SELECT ?", (2**64,))
    if body.get("reject"):
        return Response("no", status_code=400)
    return {"id": new_id, "name": "ção"}


@api.get("/api/_test/count")
def count_items(ctx: Ctx) -> Any:
    return {"count": ctx.conn.execute("SELECT COUNT(*) FROM machines").fetchone()[0]}


def build() -> TestClient:
    app = create_app()
    app.include_router(api.router)
    return TestClient(app, raise_server_exceptions=False)


@pytest.fixture
def test_client(db_path: str) -> Iterator[TestClient]:
    with build() as client:
        yield client


def total(client: TestClient) -> int:
    value: int = client.get("/api/_test/count").json()["count"]
    return value


def send(client: TestClient, content: str | bytes, key: str = "k", url: str = URL) -> Any:
    return client.post(url, content=content, headers={"Idempotency-Key": key})


def assert_invalid(call: Any) -> None:
    with pytest.raises(ApiError) as error:
        call()
    assert (error.value.status, error.value.body) == (422, {"error": "INVALID"})


@pytest.mark.parametrize("value", [True, 1.0, "1", None, 2**63, 0])
def test_get_int_rejects(value: object) -> None:
    assert_invalid(lambda: v.get_int({"n": value}, "n", minimum=1))


def test_validation() -> None:
    assert v.get_int({"n": 3}, "n", minimum=3, maximum=3) == 3
    assert v.get_text({"t": "  a "}, "t") == "a"
    assert v.get_choice({"c": "x"}, "c", ("x",)) == "x"
    assert v.get_bool({}, "b", True) is True
    assert v.get_datetime({"d": "2024-02-29T23:59"}, "d") == "2024-02-29T23:59"
    assert v.get_time({"t": "00:00"}, "t") == "00:00"
    assert v.get_list({"l": [{}]}, "l", min_items=1) == [{}]
    assert v.query_int({"q": "-2"}, "q") == -2
    assert v.query_int({}, "q", required=False) is None
    for text in ["  ", "\ud800", 1]:
        assert_invalid(partial(v.get_text, {"t": text}, "t"))
    assert_invalid(lambda: v.get_choice({"c": []}, "c", {"x"}))
    assert_invalid(lambda: v.get_bool({"b": None}, "b", False))
    for text in ["2025-02-29T00:00", "2025-01-01 00:00", "2025-01-01T24:00", "0000-01-01T00:00",
                 "2025-01-01T00:00\n", "２025-01-01T00:00", None]:
        assert_invalid(partial(v.parse_datetime_text, text))
    for text in ["24:00", "8:00", "08:60"]:
        assert_invalid(partial(v.get_time, {"t": text}, "t"))
    assert_invalid(lambda: v.get_list({"l": [1]}, "l"))
    assert_invalid(lambda: v.get_list({"l": []}, "l", min_items=1))
    for text in ["+1", " 1", "1.0", "", "9" * 5000]:
        assert_invalid(partial(v.query_int, {"q": text}, "q"))
    assert_invalid(lambda: v.query_int({}, "q"))


def test_time_and_money() -> None:
    assert to_minutes("0001-01-01T00:00") == 0
    assert to_minutes("2026-01-05T00:00") % 10080 == 0
    assert from_minutes(0) == "0001-01-01T00:00"
    assert from_minutes(to_minutes("9999-12-31T23:59")) == "9999-12-31T23:59"
    with pytest.raises(OverflowError):
        from_minutes(to_minutes("9999-12-31T23:59") + 1)
    assert [round_half_up(n, 2) for n in (0, 1, 3, 4)] == [0, 1, 2, 2]
    assert round_half_up(10**30 + 1, 2) == 5 * 10**29 + 1


def test_init_db_is_idempotent_and_creates_parent(tmp_path: Any) -> None:
    path = str(tmp_path / "a" / "b.db")
    init_db(path)
    init_db(path)
    with read_tx(path) as conn:
        assert conn.execute("PRAGMA foreign_key_check").fetchall() == []


def test_http_errors(test_client: TestClient) -> None:
    assert test_client.get("/nope").json() == {"error": "NOT_FOUND"}
    assert test_client.get("/api/_test/count/").status_code == 404
    assert test_client.delete("/api/_test/count").json() == {"error": "METHOD_NOT_ALLOWED"}


@pytest.mark.parametrize(
    "content",
    [b"", b"[]", b"{", b"\xff", b'{"rate":NaN}', b'{"rate":1e999}', b"[" * 100_000,
     b'{"rate":' + b"9" * 5000 + b"}", b'{"rate":1.0}', b'{"rate":1,"big":true}'],
)
def test_invalid_bodies(test_client: TestClient, content: bytes) -> None:
    for response in (test_client.post(URL, content=content), send(test_client, content)):
        assert (response.status_code, response.json()) == (422, {"error": "INVALID"})
    assert total(test_client) == 0


@pytest.mark.parametrize("bad_id", ["2", "x", "-1", "１", "9" * 5000, str(2**63)])
def test_not_found_before_invalid(test_client: TestClient, bad_id: str) -> None:
    response = test_client.post(f"/api/_test/items/{bad_id}", content=b"{")
    assert response.json() == {"error": "NOT_FOUND"}


def test_replay(test_client: TestClient) -> None:
    first = send(test_client, '{"rate": 1, "x": 2}')
    again = send(test_client, '{"x":2,"rate":1}')
    assert first.status_code == again.status_code == 201
    assert first.content == again.content == '{"id":1,"name":"ção"}'.encode()
    assert first.headers["content-type"] == again.headers["content-type"]
    assert total(test_client) == 1
    send(test_client, '{"rate":1}', key="")
    send(test_client, '{"rate":1}', key="")
    assert total(test_client) == 3


def test_key_conflict_keeps_error_order(test_client: TestClient) -> None:
    send(test_client, '{"rate":1,"x":1}')
    for other in ['{"rate":1,"x":1.0}', '{"rate":1,"x":true}', '{"rate":1,"x":1,"fail":1}',
                  '{"rate":1,"crash":1}', '{"rate":1,"reject":1}']:
        response = send(test_client, other)
        assert (response.status_code, response.json()) == (
            409, {"error": "IDEMPOTENCY_CONFLICT"}
        )
    assert send(test_client, "{}").json() == {"error": "INVALID"}
    missing = send(test_client, "{}", url="/api/_test/items/2")
    assert missing.json() == {"error": "NOT_FOUND"}
    assert total(test_client) == 1


def test_errors_roll_back_and_are_not_stored(test_client: TestClient) -> None:
    for flag, status in [("fail", 409), ("crash", 500), ("reject", 400), ("big", 422)]:
        response = send(test_client, f'{{"rate":1,"{flag}":1}}', key=flag)
        assert response.status_code == status
        assert send(test_client, '{"rate":1}', key=flag).status_code == 201
    assert total(test_client) == 4


def test_concurrent_same_key(test_client: TestClient) -> None:
    with ThreadPoolExecutor(max_workers=16) as pool:
        responses = list(pool.map(lambda _: send(test_client, '{"rate":1}'), range(48)))
    assert {(r.status_code, r.content) for r in responses} == {
        (201, responses[0].content)
    }
    assert total(test_client) == 1


def test_replay_after_restart(db_path: str) -> None:
    with build() as client:
        first = send(client, '{"rate":1}')
    with build() as client:
        assert send(client, '{"rate":1}').content == first.content
        assert total(client) == 1
