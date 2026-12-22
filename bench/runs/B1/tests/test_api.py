import json
import socket
import threading
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest

from app.db import Database

from .conftest import API_KEY, DONE, FakeLLM, Step, chunk, running_app, wait_until


def new_chat(client: httpx.Client, title: str = "Chat") -> int:
    response = client.post("/api/chats", json={"title": title})
    assert response.status_code == 201
    chat_id: int = response.json()["id"]
    return chat_id


def events(lines: Iterator[str]) -> Iterator[dict[str, Any]]:
    # iter_lines quebraria em U+2028; aqui o texto é acumulado e separado por "\n\n".
    buffer = ""
    for text in lines:
        buffer += text
        while "\n\n" in buffer:
            frame, buffer = buffer.split("\n\n", 1)
            yield json.loads(frame.removeprefix("data: "))


def send(client: httpx.Client, chat_id: int, content: str = "oi") -> list[dict[str, Any]]:
    with client.stream("POST", f"/api/chats/{chat_id}/messages", json={"content": content}) as r:
        assert r.status_code == 200
        return list(events(r.iter_text()))


def messages(client: httpx.Client, chat_id: int) -> list[tuple[str, str]]:
    chat = client.get(f"/api/chats/{chat_id}").json()
    return [(m["role"], m["content"]) for m in chat["messages"]]


def assert_failed(client: httpx.Client, chat_id: int, result: list[dict[str, Any]]) -> None:
    assert set(result[-1]) == {"error"} and result[-1]["error"]
    assert not any("done" in e for e in result)
    assert API_KEY not in json.dumps(result)
    assert messages(client, chat_id) == [("user", "oi")]


def test_crud_and_ordering(client: httpx.Client) -> None:
    response = client.post("/api/chats", json={"title": "  A  "})
    assert response.status_code == 201
    first = response.json()
    assert set(first) == {"id", "title", "created_at"} and first["title"] == "  A  "
    second = new_chat(client, "B")
    assert [c["id"] for c in client.get("/api/chats").json()] == [second, first["id"]]
    send(client, first["id"])
    listed = client.get("/api/chats").json()
    assert [c["id"] for c in listed] == [first["id"], second]
    assert listed[0] == first
    chat = client.get(f"/api/chats/{first['id']}").json()
    assert [set(m) for m in chat["messages"]] == [{"id", "role", "content"}] * 2
    response = client.delete(f"/api/chats/{first['id']}")
    assert response.status_code == 204 and response.content == b""
    assert client.get(f"/api/chats/{first['id']}").status_code == 404
    assert new_chat(client) > second


def test_delete_cascades(client: httpx.Client, env: Path) -> None:
    chat_id = new_chat(client)
    send(client, chat_id)
    client.delete(f"/api/chats/{chat_id}")
    with Database(str(env / "sub" / "dir" / "chat.db"))._connect() as conn:
        assert conn.execute("SELECT COUNT(*) FROM messages").fetchone()[0] == 0


@pytest.mark.parametrize("chat_id", ["999", "0", "-1", str(2**63), "9" * 30, "9" * 5000])
def test_missing_chat(client: httpx.Client, chat_id: str) -> None:
    url = f"/api/chats/{chat_id}"
    assert client.get(url).status_code == 404
    assert client.delete(url).status_code == 404
    for _ in range(2):  # a segunda vez não pode dar 409
        assert client.post(url + "/messages", json={"content": "x"}).status_code == 404


@pytest.mark.parametrize("value", [None, '""', '"  \\n "', "1", '"\\ud800"', '"a\\udfffb"'])
def test_invalid_text(client: httpx.Client, value: str | None) -> None:
    chat_id = new_chat(client)
    for url, key in (("/api/chats", "title"), (f"/api/chats/{chat_id}/messages", "content")):
        body = "{}" if value is None else f'{{"{key}": {value}}}'
        response = client.post(url, content=body, headers={"Content-Type": "application/json"})
        assert response.status_code == 422
        assert response.json()["detail"]
    assert messages(client, chat_id) == []


def test_content_limit_and_preservation(client: httpx.Client) -> None:
    chat_id = new_chat(client)
    url = f"/api/chats/{chat_id}/messages"
    assert client.post(url, json={"content": "a" * 4001}).status_code == 422
    exact = " " + "é" * 3998 + "\n"
    send(client, chat_id, exact)
    assert messages(client, chat_id)[0] == ("user", exact)


def test_stream_request_and_history(client: httpx.Client, llm: FakeLLM) -> None:
    chat_id = new_chat(client)
    odd = "linha\u2028outra\u0085fim"
    raw = chunk(odd)
    llm.reply(
        b": keep-alive\r\n\r\n",
        b'data: {"choices":[]}\n\n',
        b'data: {"choices":[{}]}\n\n',
        chunk(reasoning_content="segredo do raciocínio"),
        b'data:{"choices":[{"delta":{"content":null}}]}\r\n\r\n',
        chunk(""),
        raw[:-9],  # evento partido entre leituras
        raw[-9:],
        chunk(" 😀", finish="stop").replace(b"\n", b"\r\n"),
        DONE,
    )
    with client.stream("POST", f"/api/chats/{chat_id}/messages", json={"content": "um"}) as r:
        assert r.headers["content-type"].startswith("text/event-stream")
        assert r.headers["cache-control"] == "no-cache"
        assert r.headers["x-accel-buffering"] == "no"
        result = list(events(r.iter_text()))
    assert result[:-1] == [{"delta": odd}, {"delta": " 😀"}]
    saved = client.get(f"/api/chats/{chat_id}").json()["messages"]
    assert result[-1] == {"done": True, "message_id": saved[-1]["id"]}
    assert saved[-1]["content"] == odd + " 😀"

    send(client, chat_id, "dois")
    request = llm.requests[-1]
    assert request["path"] == "/v1/chat/completions"
    assert request["authorization"] == f"Bearer {API_KEY}"
    assert request["body"] == {
        "model": "modelo-teste",
        "stream": True,
        "messages": [
            {"role": "user", "content": "um"},
            {"role": "assistant", "content": odd + " 😀"},
            {"role": "user", "content": "dois"},
        ],
    }


@pytest.mark.parametrize("steps", [(chunk("a", finish="stop"),), (chunk("a"), DONE)])
def test_either_terminator_is_enough(
    client: httpx.Client, llm: FakeLLM, steps: tuple[bytes, ...]
) -> None:
    llm.reply(*steps)
    assert send(client, new_chat(client))[-1]["done"] is True


@pytest.mark.parametrize(
    "steps",
    [
        (chunk("parcial"), "drop"),
        (chunk("parcial"),),
        (chunk("parcial"), b'data: {"error":{"message":"x"}}\n\n', DONE),
        (chunk("parcial"), b"data: {quebrado\n\n", DONE),
        (chunk("parcial", finish="insufficient_system_resource"), DONE),
        (chunk(reasoning_content="só raciocínio", finish="stop"), DONE),
        (b"data: [1]\n\n", DONE),
        (b"data: \xff\n\n", DONE),
        (),
    ],
)
def test_stream_failures(client: httpx.Client, llm: FakeLLM, steps: tuple[Step, ...]) -> None:
    llm.reply(*steps)
    chat_id = new_chat(client)
    assert_failed(client, chat_id, send(client, chat_id))
    assert len(llm.requests) == 1
    assert send(client, chat_id)[-1]["done"] is True


@pytest.mark.parametrize("status", [429, 500, 503])
def test_retry_recovers(client: httpx.Client, llm: FakeLLM, status: int) -> None:
    llm.reply(status=status)
    llm.reply(status=status)
    assert send(client, new_chat(client))[-1]["done"] is True
    assert len(llm.requests) == 3


@pytest.mark.parametrize(("status", "attempts"), [(429, 3), (502, 3), (400, 1), (401, 1)])
def test_definitive_status(client: httpx.Client, llm: FakeLLM, status: int, attempts: int) -> None:
    for _ in range(3):
        llm.reply(API_KEY.encode(), status=status)
    chat_id = new_chat(client)
    assert_failed(client, chat_id, send(client, chat_id))
    assert len(llm.requests) == attempts


@pytest.mark.parametrize(
    ("name", "value"),
    [("LLM_BASE_URL", "http://127.0.0.1:1"), ("LLM_BASE_URL", ""), ("LLM_API_KEY", API_KEY + "\n")],
)
def test_unreachable_or_misconfigured(
    env: Path,
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
    name: str,
    value: str,
) -> None:
    monkeypatch.setenv(name, value)
    with running_app(env) as client:
        chat_id = new_chat(client)
        assert_failed(client, chat_id, send(client, chat_id))
    assert API_KEY not in caplog.text


def test_delta_arrives_early_and_409(client: httpx.Client, llm: FakeLLM) -> None:
    chat_id, other = new_chat(client), new_chat(client)
    gate = threading.Event()
    llm.reply(chunk("primeiro"), gate, chunk("segundo"), DONE)
    url = f"/api/chats/{chat_id}/messages"
    with client.stream("POST", url, json={"content": "oi"}) as response:
        stream = events(response.iter_text())
        assert next(stream) == {"delta": "primeiro"}  # antes de o LLM terminar
        assert client.post(url, json={"content": "rejeitada"}).status_code == 409
        assert send(client, other)[-1]["done"] is True
        gate.set()
        assert next(stream) == {"delta": "segundo"}
        assert next(stream)["done"] is True
        # Reserva já liberada ao receber o evento final.
        assert send(client, chat_id, "depois")[-1]["done"] is True
    assert [c for r, c in messages(client, chat_id) if r == "user"] == ["oi", "depois"]


def test_disconnect_during_stream(client: httpx.Client, llm: FakeLLM) -> None:
    chat_id = new_chat(client)
    llm.reply(chunk("parcial"), threading.Event(), DONE)
    url = f"/api/chats/{chat_id}/messages"
    with client.stream("POST", url, json={"content": "oi"}) as response:
        assert next(events(response.iter_text())) == {"delta": "parcial"}
    assert llm.disconnected.wait(5), "a chamada ao LLM não foi cancelada"
    assert messages(client, chat_id) == [("user", "oi")]
    assert send(client, chat_id)[-1]["done"] is True


def test_disconnect_before_response(client: httpx.Client, llm: FakeLLM) -> None:
    chat_id = new_chat(client)
    llm.hang_on = "oi"
    body = b'{"content":"oi"}'
    with socket.create_connection((client.base_url.host, client.base_url.port or 0)) as sock:
        sock.sendall(
            f"POST /api/chats/{chat_id}/messages HTTP/1.1\r\nHost: x\r\n"
            f"Content-Type: application/json\r\nContent-Length: {len(body)}\r\n\r\n".encode()
            + body
        )
    wait_until(lambda: messages(client, chat_id))

    def released() -> bool:
        return client.post(f"/api/chats/{chat_id}/messages", json={"content": "x"}).is_success

    wait_until(released)
    assert messages(client, chat_id)[:2] == [("user", "oi"), ("user", "x")]


@pytest.mark.parametrize("role", ["user", "assistant"])
def test_save_failure_releases_chat(
    client: httpx.Client, monkeypatch: pytest.MonkeyPatch, role: str
) -> None:
    chat_id = new_chat(client)
    original = Database.add_message

    def broken(self: Database, key: int, who: str, content: str) -> int | None:
        if who == role:
            raise RuntimeError("disco cheio")
        return original(self, key, who, content)

    url = f"/api/chats/{chat_id}/messages"
    with monkeypatch.context() as patch:
        patch.setattr(Database, "add_message", broken)
        if role == "user":
            with httpx.Client(base_url=client.base_url, trust_env=False) as other:
                assert other.post(url, json={"content": "oi"}).status_code == 500
        else:
            assert set(send(client, chat_id)[-1]) == {"error"}
    with httpx.Client(base_url=client.base_url, trust_env=False) as fresh:
        assert send(fresh, chat_id)[-1]["done"] is True


def test_delete_during_generation(client: httpx.Client, llm: FakeLLM, env: Path) -> None:
    chat_id = new_chat(client)
    llm.reply(chunk("parcial"), threading.Event(), DONE)
    url = f"/api/chats/{chat_id}/messages"
    with client.stream("POST", url, json={"content": "oi"}) as response:
        stream = events(response.iter_text())
        next(stream)
        assert client.delete(f"/api/chats/{chat_id}").status_code == 204
        rest = list(stream)
    assert len(rest) == 1 and set(rest[0]) == {"error"}
    assert llm.disconnected.wait(5)
    assert client.post(url, json={"content": "oi"}).status_code == 404
    with Database(str(env / "sub" / "dir" / "chat.db"))._connect() as conn:
        assert conn.execute("SELECT COUNT(*) FROM messages").fetchone()[0] == 0


def test_restart_keeps_data(env: Path) -> None:
    with running_app(env) as client:
        chat_id = new_chat(client)
        other = new_chat(client)
        send(client, chat_id)
        before = client.get(f"/api/chats/{chat_id}").json()
    with running_app(env) as client:
        assert client.get(f"/api/chats/{chat_id}").json() == before
        assert [c["id"] for c in client.get("/api/chats").json()] == [chat_id, other]


def test_page_and_static(client: httpx.Client) -> None:
    for url in ("/", "/static/index.html"):
        response = client.get(url)
        assert response.status_code == 200 and response.text == "<p>ok</p>"
        assert response.headers["content-security-policy"] == "default-src 'self'"
