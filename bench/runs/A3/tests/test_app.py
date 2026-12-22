import json
import threading
from collections.abc import Iterator
from typing import Any

import httpx
import pytest

from app.config import Settings
from app.main import create_app

from .conftest import DONE, FakeLLM, chunk, serve, wait_until


def new_chat(api: httpx.Client, title: str = "Chat") -> int:
    response = api.post("/api/chats", json={"title": title})
    assert response.status_code == 201
    chat_id: int = response.json()["id"]
    return chat_id


def events_of(response: httpx.Response) -> Iterator[dict[str, Any]]:
    for line in response.iter_lines():
        if line:
            assert line.startswith("data: ")
            yield json.loads(line[6:])


def send(api: httpx.Client, chat_id: int, content: str = "Oi") -> list[dict[str, Any]]:
    with api.stream("POST", f"/api/chats/{chat_id}/messages", json={"content": content}) as r:
        assert r.status_code == 200
        assert r.headers["content-type"].startswith("text/event-stream")
        return list(events_of(r))


def history(api: httpx.Client, chat_id: int) -> list[tuple[str, str]]:
    messages = api.get(f"/api/chats/{chat_id}").json()["messages"]
    return [(m["role"], m["content"]) for m in messages]


def test_chat_crud(api: httpx.Client) -> None:
    created = api.post("/api/chats", json={"title": "Um"}).json()
    assert set(created) == {"id", "title", "created_at"}
    assert api.get(f"/api/chats/{created['id']}").json() == {**created, "messages": []}
    send(api, created["id"])
    response = api.delete(f"/api/chats/{created['id']}")
    assert (response.status_code, response.content) == (204, b"")
    assert api.get("/api/chats").json() == []
    assert new_chat(api) != created["id"]  # ids não são reaproveitados


def test_list_is_ordered_by_activity(api: httpx.Client) -> None:
    a, b, c = (new_chat(api, t) for t in "abc")
    send(api, a)
    assert [chat["id"] for chat in api.get("/api/chats").json()] == [a, c, b]


@pytest.mark.parametrize("chat_id", ["999", "0", "-1", "abc", "9" * 30])
def test_missing_chat_is_404(api: httpx.Client, chat_id: str) -> None:
    url = f"/api/chats/{chat_id}"
    assert api.get(url).status_code == 404
    assert api.delete(url).status_code == 404
    assert api.post(f"{url}/messages", json={"content": "x"}).status_code == 404


def test_invalid_input_is_422(api: httpx.Client, llm: FakeLLM) -> None:
    chat_id = new_chat(api)
    bodies = [b'"%s"' % s for s in (b"", b"  \\n\\t", b"\\ud800")] + [b"null", b"1", b"NaN"]
    for body in bodies:
        for url, field in (
            ("/api/chats", b"title"),
            (f"/api/chats/{chat_id}/messages", b"content"),
        ):
            response = api.post(
                url,
                content=b'{"%s": %s}' % (field, body),
                headers={"Content-Type": "application/json"},
            )
            assert response.status_code == 422, (url, body)
    url = f"/api/chats/{chat_id}/messages"
    assert api.post(url, json={"content": "x" * 4001}).status_code == 422
    assert history(api, chat_id) == []
    assert llm.requests == []
    assert send(api, chat_id, "é" * 4000)[-1]["done"] is True


def test_stream_saves_and_sends_full_history(api: httpx.Client, llm: FakeLLM) -> None:
    chat_id = new_chat(api)
    first = send(api, chat_id, "um")
    message_id = api.get(f"/api/chats/{chat_id}").json()["messages"][1]["id"]
    assert first == [{"delta": "Olá"}, {"delta": "!"}, {"done": True, "message_id": message_id}]
    send(api, chat_id, "dois")
    assert llm.requests[1] == {
        "model": "fake",
        "stream": True,
        "messages": [
            {"role": "user", "content": "um"},
            {"role": "assistant", "content": "Olá!"},
            {"role": "user", "content": "dois"},
        ],
    }
    assert llm.headers[0]["authorization"] == "Bearer segredo"


def test_reasoning_and_odd_chunks(api: httpx.Client, llm: FakeLLM) -> None:
    llm.scripts = [
        [
            b": keep-alive\n\n",
            chunk(None, reasoning_content="secreto"),
            chunk("", reasoning_content="secreto"),
            'data:{"choices":[{"delta":{"content":"a\u2028b"}}]}\r\n\r\n'.encode(),
            chunk("\ud83d"),
            chunk("\ude00"),
            b'data: {"choices":[],"usage":{}}\n\n',
            DONE,
        ]
    ]
    chat_id = new_chat(api)
    events = send(api, chat_id)
    assert "secreto" not in json.dumps(events)
    assert events[0] == {"delta": "a\u2028b"}
    assert history(api, chat_id)[1] == ("assistant", "a\u2028b😀")


@pytest.mark.parametrize("statuses", [[429], [500, 503]])
def test_retries_then_succeeds(api: httpx.Client, llm: FakeLLM, statuses: list[int]) -> None:
    llm.scripts = [*statuses]
    chat_id = new_chat(api)
    assert send(api, chat_id)[-1]["done"] is True
    assert len(llm.requests) == len(statuses) + 1
    assert len(history(api, chat_id)) == 2


@pytest.mark.parametrize(
    ("scripts", "attempts", "deltas"),
    [
        ([500, 429, 503, 500], 3, 0),
        ([401], 1, 0),
        ([[chunk("par"), RuntimeError("queda")]], 1, 1),
        ([[chunk("par")]], 1, 1),  # fim sem [DONE]
        ([[chunk("par"), b'data: {"error":{"message":"x"}}\n\n']], 1, 1),
        ([[b"data: {quebrado\n\n"]], 1, 0),
        ([[chunk(None, reasoning_content="só isso"), DONE]], 1, 0),
    ],
)
def test_failures(
    api: httpx.Client, llm: FakeLLM, scripts: list[Any], attempts: int, deltas: int
) -> None:
    llm.scripts = scripts
    chat_id = new_chat(api)
    events = send(api, chat_id)
    assert [list(e) for e in events] == [["delta"]] * deltas + [["error"]]
    assert "segredo" not in json.dumps(events)
    assert len(llm.requests) == attempts
    assert history(api, chat_id) == [("user", "Oi")]
    llm.scripts = []
    assert send(api, chat_id, "de novo")[-1]["done"] is True


def test_unreachable_llm(tmp_path: Any) -> None:
    config = Settings(str(tmp_path / "c.db"), "http://127.0.0.1:1", "m", "")
    with serve(create_app(config)) as url, httpx.Client(base_url=url, timeout=15) as api:
        chat_id = new_chat(api)
        assert [list(e) for e in send(api, chat_id)] == [["error"]]
        assert history(api, chat_id) == [("user", "Oi")]


def test_busy_chat_is_409_and_others_work(api: httpx.Client, llm: FakeLLM) -> None:
    gate = threading.Event()
    llm.scripts = [[chunk("a"), gate, chunk("b"), DONE]]
    busy, other = new_chat(api), new_chat(api)
    url = f"/api/chats/{busy}/messages"
    with api.stream("POST", url, json={"content": "Oi"}) as r:
        events = events_of(r)
        assert next(events) == {"delta": "a"}  # chega antes do fim: é streaming de fato
        assert api.post(url, json={"content": "x"}).status_code == 409
        assert send(api, other)[-1]["done"] is True
        gate.set()
        assert [list(e)[0] for e in events] == ["delta", "done"]
        # Liberado já no evento final.
    assert history(api, busy) == [("user", "Oi"), ("assistant", "ab")]
    assert send(api, busy)[-1]["done"] is True


def test_client_disconnect_frees_chat(api: httpx.Client, llm: FakeLLM) -> None:
    llm.scripts = [[chunk("a"), threading.Event()]]
    chat_id = new_chat(api)
    with api.stream("POST", f"/api/chats/{chat_id}/messages", json={"content": "Oi"}) as r:
        next(events_of(r))
    wait_until(llm.closed.is_set)  # a chamada ao LLM também é encerrada
    assert history(api, chat_id) == [("user", "Oi")]
    assert send(api, chat_id)[-1]["done"] is True


def test_delete_while_generating(api: httpx.Client, llm: FakeLLM) -> None:
    gate = threading.Event()
    llm.scripts = [[chunk("a"), gate, DONE]]
    chat_id = new_chat(api)
    with api.stream("POST", f"/api/chats/{chat_id}/messages", json={"content": "Oi"}) as r:
        events = events_of(r)
        next(events)
        assert api.delete(f"/api/chats/{chat_id}").status_code == 204
        gate.set()
        assert [list(e) for e in events] == [["error"]]
    assert api.get(f"/api/chats/{chat_id}").status_code == 404


def test_data_survives_restart(settings: Settings) -> None:
    with serve(create_app(settings)) as url, httpx.Client(base_url=url) as api:
        chat_id = new_chat(api, "Persistente")
        send(api, chat_id)
    with serve(create_app(settings)) as url, httpx.Client(base_url=url) as api:
        assert api.get("/api/chats").json()[0]["title"] == "Persistente"
        assert history(api, chat_id) == [("user", "Oi"), ("assistant", "Olá!")]


def test_interface(api: httpx.Client) -> None:
    page = api.get("/")
    assert page.status_code == 200
    assert page.headers["content-type"].startswith("text/html")
    assert "default-src 'self'" in page.headers["content-security-policy"]
    script = api.get("/static/app.js")
    assert script.status_code == 200
    for sink in ("innerHTML", "outerHTML", "insertAdjacentHTML", "document.write"):
        assert sink not in script.text
