import json
import socket
import threading
import time
from typing import Any

import httpx
import pytest

from app.main import create_app
from app.settings import Settings
from tests.fake import ABORT, DONE, HANG, FakeLLM, Reply, data, delta, serve


def new_chat(client: httpx.Client, title: str = "t") -> int:
    response = client.post("/api/chats", json={"title": title})
    assert response.status_code == 201
    return int(response.json()["id"])


def parse(text: str) -> list[dict[str, Any]]:
    return [json.loads(block.removeprefix("data: ")) for block in text.split("\n\n") if block]


def send(client: httpx.Client, chat: int, content: str = "oi") -> list[dict[str, Any]]:
    response = client.post(f"/api/chats/{chat}/messages", json={"content": content})
    assert response.status_code == 200
    return parse(response.text)


def history(client: httpx.Client, chat: int) -> list[tuple[str, str]]:
    messages = client.get(f"/api/chats/{chat}").json()["messages"]
    return [(m["role"], m["content"]) for m in messages]


def wait_free(client: httpx.Client, chat: int) -> None:
    deadline = time.monotonic() + 5
    while True:
        response = client.post(f"/api/chats/{chat}/messages", json={"content": "de novo"})
        if response.status_code != 409:
            assert "done" in parse(response.text)[-1]
            return
        assert time.monotonic() < deadline
        time.sleep(0.02)


def test_crud_order_and_cascade(client: httpx.Client) -> None:
    created = client.post("/api/chats", json={"title": "  a  "}).json()
    assert set(created) == {"id", "title", "created_at"} and created["title"] == "  a  "
    a, b = created["id"], new_chat(client, "b")
    assert [c["id"] for c in client.get("/api/chats").json()] == [b, a]
    send(client, a)
    assert [c["id"] for c in client.get("/api/chats").json()] == [a, b]
    assert client.delete(f"/api/chats/{b}").status_code == 204
    assert client.delete(f"/api/chats/{a}").status_code == 204
    assert client.get("/api/chats").json() == []
    assert new_chat(client) > b
    assert history(client, b + 1) == []


@pytest.mark.parametrize("chat", ["999", str(2**63), "9" * 5000, "-1", "abc"])
def test_not_found(client: httpx.Client, chat: str) -> None:
    assert client.get(f"/api/chats/{chat}").status_code == 404
    assert client.delete(f"/api/chats/{chat}").status_code == 404
    response = client.post(f"/api/chats/{chat}/messages", json={"content": "x"})
    assert response.status_code == 404


@pytest.mark.parametrize(
    "raw", ['""', '"  \\n "', '"\\ud800"', "1", "null", "[]", '"' + "a" * 4001 + '"']
)
def test_invalid_content(client: httpx.Client, llm: FakeLLM, raw: str) -> None:
    chat = new_chat(client)
    headers = {"Content-Type": "application/json"}
    response = client.post(
        f"/api/chats/{chat}/messages", content=f'{{"content": {raw}}}', headers=headers
    )
    assert response.status_code == 422
    assert response.json() == {"detail": "Dados inválidos."}
    if len(raw) < 100:
        response = client.post("/api/chats", content=f'{{"title": {raw}}}', headers=headers)
        assert response.status_code == 422
    assert history(client, chat) == [] and llm.requests == []


def test_limit_and_text_kept_as_sent(client: httpx.Client) -> None:
    chat = new_chat(client)
    content = " " + "é" * 3998 + " "
    send(client, chat, content)
    assert history(client, chat)[0] == ("user", content)


def test_stream_request_and_history(client: httpx.Client, llm: FakeLLM) -> None:
    llm.replies.append(Reply([delta("Ol"), delta("á"), delta(finish="stop")]))
    chat = new_chat(client)
    response = client.post(f"/api/chats/{chat}/messages", json={"content": "um"})
    assert response.headers["content-type"].startswith("text/event-stream")
    assert response.headers["cache-control"] == "no-cache"
    assert response.headers["x-accel-buffering"] == "no"
    events = parse(response.text)
    saved = client.get(f"/api/chats/{chat}").json()["messages"][-1]
    assert events == [{"delta": "Ol"}, {"delta": "á"}, {"done": True, "message_id": saved["id"]}]
    send(client, chat, "dois")
    request = llm.requests[-1]
    assert request["path"] == "/chat/completions"
    assert request["headers"]["Authorization"] == "Bearer segredo-123"
    assert request["body"] == {
        "model": "modelo-x",
        "stream": True,
        "messages": [
            {"role": "user", "content": "um"},
            {"role": "assistant", "content": "Olá"},
            {"role": "user", "content": "dois"},
        ],
    }


def test_parser_edge_cases(client: httpx.Client, llm: FakeLLM) -> None:
    text = "a\u2028b\u0085c é 😀"
    raw = delta(text).replace(b"data: ", b"data:").replace(b"\n", b"\r\n")
    split = [raw[i : i + 1] for i in range(len(raw))]
    noise = [
        b": keep-alive\n\n",
        data({"choices": []}),
        data({"usage": {}}),
        data({"choices": [{"delta": {"content": None}}]}),
        delta(reasoning_content="pensando"),
    ]
    llm.replies.append(Reply([*noise, *split, DONE]))
    chat = new_chat(client)
    events = send(client, chat)
    assert events[0] == {"delta": text} and events[-1]["done"]
    assert "pensando" not in str(events)
    assert history(client, chat)[-1] == ("assistant", text)


def test_surrogates_from_llm(client: httpx.Client, llm: FakeLLM) -> None:
    chunks: list[bytes | threading.Event | str] = [
        b'data: {"choices":[{"delta":{"content":"%s"}}]}\n\n' % part
        for part in (rb"\ud83d", rb"\ude00", rb"\ud800")
    ]
    llm.replies.append(Reply([*chunks, DONE]))
    chat = new_chat(client)
    assert send(client, chat)[-1]["done"]
    assert history(client, chat)[-1] == ("assistant", "😀\ufffd")


@pytest.mark.parametrize(
    "reply",
    [
        Reply([delta("parcial")]),
        Reply([delta("parcial"), ABORT]),
        Reply([delta("parcial"), data({"error": {"message": "segredo-123"}}), DONE]),
        Reply([delta("parcial"), b"data: {quebrado\n\n", DONE]),
        Reply([delta("parcial"), b"data: [1]\n\n", DONE]),
        Reply([delta(reasoning_content="só isso"), DONE]),
        Reply([], status=400),
        Reply([], status=401),
    ],
)
def test_failures(client: httpx.Client, llm: FakeLLM, reply: Reply) -> None:
    llm.replies.append(reply)
    chat = new_chat(client)
    events = send(client, chat)
    assert "error" in events[-1] and not any("done" in e for e in events)
    assert "segredo" not in str(events)
    assert len(llm.requests) == 1
    assert history(client, chat) == [("user", "oi")]
    assert send(client, chat)[-1]["done"]


@pytest.mark.parametrize("status", [429, 500, 503])
def test_retries(client: httpx.Client, llm: FakeLLM, status: int) -> None:
    chat = new_chat(client)
    llm.replies.extend([Reply([], status), Reply([], status)])
    assert send(client, chat)[-1]["done"]
    assert len(llm.requests) == 3
    llm.requests.clear()
    llm.replies.extend([Reply([], status)] * 3)
    assert "error" in send(client, chat)[-1]
    assert len(llm.requests) == 3


def test_connection_error(settings: Settings) -> None:
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        dead = f"http://127.0.0.1:{sock.getsockname()[1]}"
    broken = Settings(db_path=settings.db_path, llm_base_url=dead, llm_api_key="k\nsegredo")
    url, stop = serve(create_app(broken))
    with httpx.Client(base_url=url, timeout=10) as client:
        chat = new_chat(client)
        events = send(client, chat)
        assert list(events[-1]) == ["error"] and "segredo" not in str(events)
    stop()


def test_busy_chat_and_parallel(client: httpx.Client, llm: FakeLLM) -> None:
    release = threading.Event()
    llm.replies.append(Reply([delta("a"), release, DONE]))
    chat, other = new_chat(client), new_chat(client)
    url = f"/api/chats/{chat}/messages"
    with client.stream("POST", url, json={"content": "um"}) as response:
        lines = response.iter_lines()
        assert "delta" in next(lines)
        assert client.post(url, json={"content": "dois"}).status_code == 409
        assert history(client, chat) == [("user", "um")]
        assert send(client, other)[-1]["done"]
        release.set()
        assert any('"done"' in line for line in lines)


@pytest.mark.parametrize("last", [DONE, data({"error": "x"})])
def test_free_as_soon_as_final_event(client: httpx.Client, llm: FakeLLM, last: bytes) -> None:
    chat = new_chat(client)
    url = f"/api/chats/{chat}/messages"
    for _ in range(5):
        llm.replies.append(Reply([delta("a"), last]))
        with client.stream("POST", url, json={"content": "um"}) as response:
            for line in response.iter_lines():
                if '"done"' in line or '"error"' in line:
                    assert send(client, chat)[-1]["done"]
                    break


@pytest.mark.parametrize("before_delta", [True, False])
def test_disconnect(client: httpx.Client, llm: FakeLLM, before_delta: bool) -> None:
    llm.replies.append(Reply([HANG] if before_delta else [delta("parcial"), HANG]))
    chat = new_chat(client)
    with client.stream("POST", f"/api/chats/{chat}/messages", json={"content": "um"}) as response:
        if not before_delta:
            assert "delta" in next(response.iter_lines())
        deadline = time.monotonic() + 5
        while not llm.requests:  # só desconecta depois que a chamada ao LLM saiu
            assert time.monotonic() < deadline
            time.sleep(0.01)
    assert llm.client_closed.wait(5)
    assert history(client, chat) == [("user", "um")]
    wait_free(client, chat)


def test_disconnect_right_after_request(client: httpx.Client, llm: FakeLLM) -> None:
    chat = new_chat(client)
    body = b'{"content": "um"}'
    for _ in range(5):
        llm.replies.clear()
        llm.replies.append(Reply([HANG]))
        with socket.create_connection((client.base_url.host, client.base_url.port or 0)) as sock:
            sock.sendall(
                b"POST /api/chats/%d/messages HTTP/1.1\r\nHost: x\r\n"
                b"Content-Type: application/json\r\nContent-Length: %d\r\n\r\n%s"
                % (chat, len(body), body)
            )
        time.sleep(0.05)
        llm.replies.clear()
        wait_free(client, chat)


def test_delete_during_generation(client: httpx.Client, llm: FakeLLM) -> None:
    llm.replies.append(Reply([delta("a"), HANG]))
    chat = new_chat(client)
    with client.stream("POST", f"/api/chats/{chat}/messages", json={"content": "um"}) as response:
        lines = response.iter_lines()
        assert "delta" in next(lines)
        assert client.delete(f"/api/chats/{chat}").status_code == 204
        rest = parse("".join(f"{line}\n\n" for line in lines if line))
    assert list(rest[-1]) == ["error"]
    assert llm.client_closed.wait(5)
    assert client.get(f"/api/chats/{chat}").status_code == 404
    assert history(client, new_chat(client)) == []


def test_restart(settings: Settings) -> None:
    url, stop = serve(create_app(settings))
    with httpx.Client(base_url=url) as client:
        chat = new_chat(client)
        send(client, chat)
        before = client.get(f"/api/chats/{chat}").json()
    stop()
    url, stop = serve(create_app(settings))
    with httpx.Client(base_url=url) as client:
        assert client.get(f"/api/chats/{chat}").json() == before
    stop()


def test_static_and_security_headers(client: httpx.Client) -> None:
    for path in ("/", "/static/index.html", "/api/chats", "/nada"):
        response = client.get(path)
        assert response.headers["content-security-policy"] == (
            "default-src 'self'; frame-ancestors 'none'; base-uri 'none'"
        )
        assert response.headers["x-content-type-options"] == "nosniff"
    assert client.get("/").text == "<p>oi</p>"
