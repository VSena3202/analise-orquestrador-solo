import json
import time
from collections.abc import Iterator
from dataclasses import replace
from typing import Any

import httpx
import pytest

from app.config import Settings
from app.main import create_app
from tests.conftest import DONE, DROP, WAIT, FakeLLM, chunk, serve


def new_chat(api: httpx.Client, title: str = "Chat") -> int:
    response = api.post("/api/chats", json={"title": title})
    assert response.status_code == 201
    chat_id = response.json()["id"]
    assert isinstance(chat_id, int)
    return chat_id


def events(response: httpx.Response) -> Iterator[dict[str, Any]]:
    for line in response.iter_lines():
        if line:
            assert line.startswith("data: ")
            yield json.loads(line[6:])


def send(api: httpx.Client, chat_id: int, content: str = "oi") -> list[dict[str, Any]]:
    response = api.post(f"/api/chats/{chat_id}/messages", json={"content": content})
    assert response.status_code == 200
    assert response.headers["content-type"].startswith("text/event-stream")
    return list(events(response))


def history(api: httpx.Client, chat_id: int) -> list[tuple[str, str]]:
    messages = api.get(f"/api/chats/{chat_id}").json()["messages"]
    return [(m["role"], m["content"]) for m in messages]


# ---------- Chats ----------


def test_chat_crud(api: httpx.Client) -> None:
    created = api.post("/api/chats", json={"title": "Olá 🌎"}).json()
    assert set(created) == {"id", "title", "created_at"}
    assert api.get("/api/chats").json() == [created]
    assert api.get(f"/api/chats/{created['id']}").json() == {**created, "messages": []}

    send(api, created["id"])
    response = api.delete(f"/api/chats/{created['id']}")
    assert (response.status_code, response.content) == (204, b"")
    assert api.get("/api/chats").json() == []
    # O id não é reaproveitado, então o chat novo não herda mensagens.
    assert new_chat(api) != created["id"]


def test_list_is_ordered_by_activity(api: httpx.Client) -> None:
    a, b, c = (new_chat(api) for _ in range(3))
    assert [chat["id"] for chat in api.get("/api/chats").json()] == [c, b, a]
    send(api, a)
    assert [chat["id"] for chat in api.get("/api/chats").json()] == [a, c, b]


@pytest.mark.parametrize("chat_id", [999, -1, 2**63, 10**30])
def test_missing_chat(api: httpx.Client, chat_id: int) -> None:
    url = f"/api/chats/{chat_id}"
    assert api.get(url).status_code == 404
    assert api.delete(url).status_code == 404
    assert api.post(f"{url}/messages", json={"content": "oi"}).status_code == 404


@pytest.mark.parametrize("value", ["", " \n\t ", None, 5, "\ud800"])
def test_invalid_text(api: httpx.Client, llm: FakeLLM, value: object) -> None:
    chat_id = new_chat(api)
    headers = {"Content-Type": "application/json"}
    for url, key in (("/api/chats", "title"), (f"/api/chats/{chat_id}/messages", "content")):
        body = json.dumps({key: value})
        assert api.post(url, content=body, headers=headers).status_code == 422
        assert api.post(url, json={}).status_code == 422
    assert history(api, chat_id) == []
    assert llm.requests == []


def test_content_limit_counts_characters(api: httpx.Client) -> None:
    chat_id = new_chat(api)
    url = f"/api/chats/{chat_id}/messages"
    assert api.post(url, json={"content": "a" * 4001}).status_code == 422
    assert "done" in send(api, chat_id, "🌎" * 4000)[-1]


# ---------- Respostas ----------


def test_stream_and_full_history(api: httpx.Client, llm: FakeLLM) -> None:
    llm.script = [
        [
            ": keep-alive\n\n",
            chunk(None, role="assistant", reasoning_content="pensando"),
            chunk("Olá\u2028"),
            chunk(", mundo\n"),
            'data: {"choices":[],"usage":{}}\n\n',
            DONE,
        ]
    ]
    chat_id = new_chat(api)
    *deltas, final = send(api, chat_id, "um")
    assert deltas == [{"delta": "Olá\u2028"}, {"delta": ", mundo\n"}]
    messages = api.get(f"/api/chats/{chat_id}").json()["messages"]
    assert final == {"done": True, "message_id": messages[-1]["id"]}
    assert set(messages[0]) == {"id", "role", "content"}

    send(api, chat_id, " dois ")
    assert llm.requests[1] == {
        "model": "modelo-falso",
        "stream": True,
        "messages": [
            {"role": "user", "content": "um"},
            {"role": "assistant", "content": "Olá\u2028, mundo\n"},
            {"role": "user", "content": " dois "},
        ],
    }
    assert llm.auth == ["Bearer chave-falsa"] * 2


def test_surrogate_pair_split_between_chunks(api: httpx.Client, llm: FakeLLM) -> None:
    half = 'data: {"choices":[{"delta":{"content":"%s"}}]}\n\n'
    llm.script = [[half % r"\ud83c", half % r"\udf0e", DONE]]
    chat_id = new_chat(api)
    assert "done" in send(api, chat_id)[-1]
    assert history(api, chat_id)[-1] == ("assistant", "🌎")


@pytest.mark.parametrize("statuses", [[429], [500, 503]])
def test_retry_then_success(api: httpx.Client, llm: FakeLLM, statuses: list[int]) -> None:
    llm.script = [*statuses]
    chat_id = new_chat(api)
    assert send(api, chat_id)[0] == {"delta": "ok"}
    assert len(llm.requests) == len(statuses) + 1
    assert history(api, chat_id) == [("user", "oi"), ("assistant", "ok")]


@pytest.mark.parametrize(
    ("script", "calls"),
    [
        ([429, 500, 502], 3),
        ([401], 1),
        ([[chunk("par"), DROP]], 1),
        ([[chunk("par")]], 1),  # fim "limpo", mas sem [DONE] nem finish_reason
        ([[chunk("par"), 'data: {"error":{"message":"x"}}\n\n', DONE]], 1),
        ([[chunk("par"), "data: {quebrado\n\n", DONE]], 1),
        ([[chunk(None, reasoning_content="só pensei"), DONE]], 1),
    ],
)
def test_failure_keeps_only_user_message(
    api: httpx.Client, llm: FakeLLM, script: list[int | list[str]], calls: int
) -> None:
    llm.script = script
    chat_id = new_chat(api)
    result = send(api, chat_id)
    assert list(result[-1]) == ["error"]
    assert "segredo" not in result[-1]["error"]
    assert not any("done" in event for event in result)
    assert len(llm.requests) == calls
    assert history(api, chat_id) == [("user", "oi")]
    # O chat continua utilizável.
    assert "done" in send(api, chat_id, "de novo")[-1]


def test_unreachable_llm(settings: Settings) -> None:
    broken = replace(settings, llm_base_url="http://127.0.0.1:1")
    with serve(create_app(broken)) as url, httpx.Client(base_url=url, timeout=20) as api:
        chat_id = new_chat(api)
        assert list(send(api, chat_id)[-1]) == ["error"]
        assert history(api, chat_id) == [("user", "oi")]


# ---------- Concorrência ----------


def test_busy_chat_and_next_message_right_after_done(api: httpx.Client, llm: FakeLLM) -> None:
    llm.script = [[chunk("a"), WAIT, chunk("b"), DONE]]
    busy, other = new_chat(api), new_chat(api)
    url = f"/api/chats/{busy}/messages"
    with api.stream("POST", url, json={"content": "oi"}) as response:
        stream = events(response)
        assert next(stream) == {"delta": "a"}  # chega antes de o LLM terminar
        assert api.post(url, json={"content": "outra"}).status_code == 409
        assert "done" in send(api, other)[-1]
        llm.gate.set()
        assert next(stream) == {"delta": "b"}
        assert "done" in next(stream)
        assert "done" in send(api, busy, "seguinte")[-1]
    assert [content for _, content in history(api, busy)] == ["oi", "ab", "seguinte", "ok"]


def test_disconnect_releases_chat(api: httpx.Client, llm: FakeLLM) -> None:
    llm.script = [[chunk("par"), WAIT, DONE]]
    chat_id = new_chat(api)
    url = f"/api/chats/{chat_id}/messages"
    with api.stream("POST", url, json={"content": "oi"}) as response:
        next(events(response))
    deadline = time.monotonic() + 5
    while (response := api.post(url, json={"content": "volta"})).status_code == 409:
        assert time.monotonic() < deadline
        time.sleep(0.02)
    assert history(api, chat_id) == [("user", "oi"), ("user", "volta"), ("assistant", "ok")]


def test_delete_while_generating(api: httpx.Client, llm: FakeLLM) -> None:
    llm.script = [[chunk("a"), WAIT, DONE]]
    chat_id = new_chat(api)
    url = f"/api/chats/{chat_id}"
    with api.stream("POST", f"{url}/messages", json={"content": "oi"}) as response:
        stream = events(response)
        next(stream)
        assert api.delete(url).status_code == 204
        llm.gate.set()
        assert list(next(stream)) == ["error"]
    assert api.get(url).status_code == 404


# ---------- Persistência e interface ----------


def test_data_survives_restart(settings: Settings) -> None:
    with serve(create_app(settings)) as url, httpx.Client(base_url=url) as api:
        chat_id = new_chat(api)
        send(api, chat_id)
        before = api.get(f"/api/chats/{chat_id}").json()
    with serve(create_app(settings)) as url, httpx.Client(base_url=url) as api:
        assert api.get(f"/api/chats/{chat_id}").json() == before


def test_interface(api: httpx.Client) -> None:
    page = api.get("/")
    assert page.status_code == 200
    assert page.headers["content-type"].startswith("text/html")
    assert "script-src 'self'" in page.headers["content-security-policy"]
    script = api.get("/static/app.js")
    assert script.status_code == 200
    for sink in ("innerHTML", "outerHTML", "insertAdjacentHTML", "document.write"):
        assert sink not in script.text
