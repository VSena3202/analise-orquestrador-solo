from collections.abc import Callable
from datetime import datetime
from typing import Any

import pytest

from tests.conftest import Api


def test_create_get_and_delete(api: Api) -> None:
    created = api.http.post("/api/chats", json={"title": "Olá 👋"})
    assert created.status_code == 201
    chat = created.json()
    assert set(chat) == {"id", "title", "created_at"}
    assert chat["title"] == "Olá 👋"
    datetime.fromisoformat(chat["created_at"])
    assert api.http.get(f"/api/chats/{chat['id']}").json() == {**chat, "messages": []}
    assert api.http.get("/api/chats").json() == [chat]

    api.send(chat["id"])
    deleted = api.http.delete(f"/api/chats/{chat['id']}")
    assert (deleted.status_code, deleted.content) == (204, b"")
    assert api.http.get("/api/chats").json() == []
    assert api.new_chat() != chat["id"]


def test_list_is_ordered_by_recent_activity(api: Api) -> None:
    first, second, third = (api.new_chat() for _ in range(3))
    api.send(first)
    assert [c["id"] for c in api.http.get("/api/chats").json()] == [first, third, second]


@pytest.mark.parametrize("chat_id", ["999", "abc", "-1", "0", "9" * 40])
def test_unknown_chat_is_404(api: Api, chat_id: str) -> None:
    url = f"/api/chats/{chat_id}"
    assert api.http.get(url).status_code == 404
    assert api.http.delete(url).status_code == 404
    assert api.http.post(f"{url}/messages", json={"content": "oi"}).status_code == 404


INVALID = ['""', '" \\n\\t "', "null", "12", "NaN", '"\\ud800"']


@pytest.mark.parametrize("value", INVALID)
def test_invalid_title_and_content_are_422(api: Api, value: str) -> None:
    chat_id = api.new_chat()
    headers = {"Content-Type": "application/json"}
    for url, key in (("/api/chats", "title"), (f"/api/chats/{chat_id}/messages", "content")):
        body = f'{{"{key}": {value}}}'
        assert api.http.post(url, content=body, headers=headers).status_code == 422
        assert api.http.post(url, json={}).status_code == 422
    assert api.messages(chat_id) == []


def test_content_limit_counts_characters(api: Api) -> None:
    chat_id = api.new_chat()
    url = f"/api/chats/{chat_id}/messages"
    assert api.http.post(url, json={"content": "é" * 4001}).status_code == 422
    assert "done" in api.send(chat_id, "👋" * 4000)[-1]


def test_data_survives_restart(start: Callable[[], Any]) -> None:
    with start() as api:
        chat_id = api.new_chat("persistente")
        api.send(chat_id, "oi")
    with start() as api:
        assert api.http.get("/api/chats").json()[0]["title"] == "persistente"
        assert api.messages(chat_id) == [("user", "oi"), ("assistant", "ok")]


def test_interface_is_served_with_strict_csp(api: Api) -> None:
    page = api.http.get("/")
    assert page.status_code == 200
    assert page.headers["content-type"].startswith("text/html")
    assert "script-src 'self'" in page.headers["content-security-policy"]
    script = api.http.get("/static/app.js")
    assert script.status_code == 200
    assert "innerHTML" not in script.text
