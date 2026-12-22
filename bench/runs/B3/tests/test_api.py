from pathlib import Path

import pytest

import app.main
from app.config import Settings
from tests.conftest import Server
from tests.fake_llm import FakeLLM, reply


def test_chat_crud_and_history(server: Server) -> None:
    response = server.client.post("/api/chats", json={"title": "  com espaços  "})
    assert response.status_code == 201
    created = response.json()
    assert set(created) == {"id", "title", "created_at"}
    assert created["title"] == "  com espaços  "

    detail = server.client.get(f"/api/chats/{created['id']}").json()
    assert detail == {**created, "messages": []}

    server.send(created["id"], " olá ")
    assert server.messages(created["id"]) == [("user", " olá "), ("assistant", "ok")]
    assert server.client.delete(f"/api/chats/{created['id']}").status_code == 204
    assert server.client.get(f"/api/chats/{created['id']}").status_code == 404
    assert server.client.get("/api/chats").json() == []


def test_list_orders_by_latest_activity(server: Server) -> None:
    first, second, third = (server.new_chat(t) for t in "abc")

    def order() -> list[int]:
        return [c["id"] for c in server.client.get("/api/chats").json()]

    assert order() == [third, second, first]
    server.send(first)
    assert order() == [first, third, second]


def test_ids_are_not_reused(server: Server) -> None:
    old = server.new_chat()
    server.client.delete(f"/api/chats/{old}")
    assert server.new_chat() > old


@pytest.mark.parametrize("chat_id", [999, 2**63, -(2**64), 10**30])
def test_missing_chat_is_404(server: Server, chat_id: int) -> None:
    url = f"/api/chats/{chat_id}"
    assert server.client.get(url).status_code == 404
    assert server.client.delete(url).status_code == 404
    assert server.client.post(url + "/messages", json={"content": "x"}).status_code == 404
    assert server.app.state.active == {}


@pytest.mark.parametrize("raw", ['""', '"  \\n\\t "', '"\\ud800"', '"a\\udfffb"', "1", "null"])
def test_invalid_text_is_422_without_echo(server: Server, raw: str) -> None:
    chat_id = server.new_chat()
    for url, key in (("/api/chats", "title"), (f"/api/chats/{chat_id}/messages", "content")):
        response = server.client.post(
            url,
            content=f'{{"{key}": {raw}}}',
            headers={"Content-Type": "application/json"},
        )
        assert response.status_code == 422
        assert all("input" not in error for error in response.json()["detail"])
    assert server.messages(chat_id) == []


def test_content_length_limit(server: Server) -> None:
    chat_id = server.new_chat()
    url = f"/api/chats/{chat_id}/messages"
    assert server.client.post(url, json={"content": "é" * 4001}).status_code == 422
    assert server.messages(chat_id) == []
    server.send(chat_id, "é" * 4000)
    assert server.messages(chat_id)[0] == ("user", "é" * 4000)


def test_full_history_is_sent_to_llm(server: Server, llm: FakeLLM) -> None:
    llm.scripts = [reply("um"), reply("dois")]
    chat_id = server.new_chat()
    server.send(chat_id, "primeira")
    server.send(chat_id, "segunda")

    request = llm.requests[1]
    assert request.path == "/v1/chat/completions"
    assert request.authorization == "Bearer sk-teste-super-secreta"
    assert request.body == {
        "model": "modelo-falso",
        "stream": True,
        "messages": [
            {"role": "user", "content": "primeira"},
            {"role": "assistant", "content": "um"},
            {"role": "user", "content": "segunda"},
        ],
    }


def test_data_survives_restart(settings: Settings) -> None:
    first = Server(settings)
    chat_id = first.new_chat("persistente")
    first.send(chat_id)
    first.stop()

    second = Server(settings)
    try:
        assert second.messages(chat_id) == [("user", "oi"), ("assistant", "ok")]
    finally:
        second.stop()


def test_page_has_security_headers(
    server: Server, tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    (tmp_path / "index.html").write_text("<p>oi</p>", encoding="utf-8")
    monkeypatch.setattr(app.main, "STATIC_DIR", tmp_path)
    response = server.client.get("/")
    assert response.status_code == 200
    assert response.headers["content-security-policy"] == (
        "default-src 'self'; base-uri 'none'; frame-ancestors 'none'"
    )
    assert response.headers["x-content-type-options"] == "nosniff"


def test_settings_from_env(monkeypatch: pytest.MonkeyPatch) -> None:
    assert Settings.from_env().db_path == "chat.db"
    monkeypatch.setenv("DB_PATH", "x/y.db")
    monkeypatch.setenv("LLM_API_KEY", "segredo\n")
    settings = Settings.from_env()
    assert (settings.db_path, settings.llm_api_key) == ("x/y.db", "segredo")
    assert "segredo" not in repr(settings)
