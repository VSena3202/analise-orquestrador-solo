import json
import time
from typing import Any

import pytest

from tests.conftest import DONE, Api, Drop, FakeLLM, Gate, Step, chunk


def wait_until(condition: Any) -> None:
    deadline = time.monotonic() + 5
    while not condition():
        assert time.monotonic() < deadline, "tempo esgotado"
        time.sleep(0.01)


def test_streams_and_saves_reply(api: Api, llm: FakeLLM) -> None:
    llm.queue([": keep-alive\n\n", chunk("Olá"), chunk(", mundo"), chunk("", "stop"), DONE])
    chat_id = api.new_chat()
    events = api.send(chat_id)
    saved = api.http.get(f"/api/chats/{chat_id}").json()["messages"]
    assert [set(m) for m in saved] == [{"id", "role", "content"}] * 2
    assert saved[1]["content"] == "Olá, mundo"
    assert events == [
        {"delta": "Olá"},
        {"delta": ", mundo"},
        {"done": True, "message_id": saved[1]["id"]},
    ]


def test_sends_full_history_in_order(api: Api, llm: FakeLLM) -> None:
    llm.queue([chunk("um"), DONE], 400, [chunk("três"), DONE])
    chat_id = api.new_chat()
    other = api.new_chat()
    api.send(chat_id, "a")
    api.send(chat_id, "b")
    api.send(chat_id, "c")
    api.send(other, "z")
    assert llm.requests[2] == {
        "model": "modelo",
        "stream": True,
        "messages": [
            {"role": "user", "content": "a"},
            {"role": "assistant", "content": "um"},
            {"role": "user", "content": "b"},
            {"role": "user", "content": "c"},
        ],
    }
    assert llm.requests[3]["messages"] == [{"role": "user", "content": "z"}]
    assert llm.auth[0] == "Bearer chave-secreta"


def test_ignores_reasoning(api: Api, llm: FakeLLM) -> None:
    llm.queue([chunk(None, reasoning_content="segredo"), chunk("resposta", "stop"), DONE])
    chat_id = api.new_chat()
    assert "segredo" not in json.dumps(api.send(chat_id))
    assert api.messages(chat_id)[1] == ("assistant", "resposta")


def test_handles_arbitrary_chunk_boundaries(api: Api, llm: FakeLLM) -> None:
    text = "ação 👋 \u2028 fim\n\ndata: x"
    raw = (chunk(text) + chunk(finish="stop") + DONE).replace("\n", "\r\n").encode()
    llm.queue([raw[i : i + 1] for i in range(len(raw))])
    chat_id = api.new_chat()
    assert api.send(chat_id)[0] == {"delta": text}
    assert api.messages(chat_id)[1] == ("assistant", text)


def test_joins_split_surrogates(api: Api, llm: FakeLLM) -> None:
    halves = [
        'data: {"choices":[{"delta":{"content":"\\ud83d"}}]}\n\n',
        'data: {"choices":[{"delta":{"content":"\\udc4b"}}]}\n\n',
    ]
    llm.queue([*halves, DONE])
    chat_id = api.new_chat()
    assert "done" in api.send(chat_id)[-1]
    assert api.messages(chat_id)[1] == ("assistant", "👋")


@pytest.mark.parametrize("statuses", [[429], [503, 500]])
def test_retries_before_first_chunk(api: Api, llm: FakeLLM, statuses: list[int]) -> None:
    llm.queue(*statuses)
    chat_id = api.new_chat()
    assert "done" in api.send(chat_id)[-1]
    assert len(llm.requests) == len(statuses) + 1
    assert api.messages(chat_id) == [("user", "oi"), ("assistant", "ok")]


@pytest.mark.parametrize(("status", "calls"), [(500, 3), (429, 3), (401, 1)])
def test_definitive_failure(api: Api, llm: FakeLLM, status: int, calls: int) -> None:
    llm.queue(*[status] * calls)
    chat_id = api.new_chat()
    events = api.send(chat_id)
    assert [set(e) for e in events] == [{"error"}]
    assert "detalhe interno" not in events[0]["error"]
    assert "chave" not in events[0]["error"]
    assert len(llm.requests) == calls
    assert api.messages(chat_id) == [("user", "oi")]
    assert "done" in api.send(chat_id)[-1]


@pytest.mark.parametrize(
    "ending",
    [
        [Drop()],
        [],
        ["data: {quebrado\n\n"],
        ['data: {"error": {"message": "x"}}\n\n'],
        [chunk(finish="insufficient_system_resource"), DONE],
    ],
)
def test_failure_midway_discards_partial(api: Api, llm: FakeLLM, ending: list[Step]) -> None:
    llm.queue([chunk("parcial"), *ending])
    chat_id = api.new_chat()
    assert [set(e) for e in api.send(chat_id)] == [{"delta"}, {"error"}]
    assert len(llm.requests) == 1
    assert api.messages(chat_id) == [("user", "oi")]
    assert "done" in api.send(chat_id)[-1]


def test_empty_reply_is_an_error(api: Api, llm: FakeLLM) -> None:
    llm.queue([chunk(None, "stop"), DONE])
    chat_id = api.new_chat()
    assert set(api.send(chat_id)[0]) == {"error"}
    assert api.messages(chat_id) == [("user", "oi")]


def test_busy_chat_is_409_and_others_work(api: Api, llm: FakeLLM) -> None:
    gate = Gate()
    llm.queue([chunk("a"), gate, chunk("b"), DONE])
    busy, other = api.new_chat(), api.new_chat()
    url = f"/api/chats/{busy}/messages"
    with api.http.stream("POST", url, json={"content": "oi"}) as response:
        lines = response.iter_lines()
        assert next(lines) == 'data: {"delta": "a"}'  # chega antes do fim da geração
        assert api.http.post(url, json={"content": "de novo"}).status_code == 409
        assert "done" in api.send(other)[-1]
        gate.opened = True
        # Assim que "done" chega, o chat já está livre.
        assert any('"done"' in line for line in lines)
        assert "done" in api.send(busy, "seguinte")[-1]
    assert [content for _, content in api.messages(busy)] == ["oi", "ab", "seguinte", "ok"]


@pytest.mark.parametrize("first", [[], [chunk("a")]])
def test_client_disconnect_frees_chat(api: Api, llm: FakeLLM, first: list[Step]) -> None:
    llm.queue([*first, Gate()])
    chat_id = api.new_chat()
    url = f"/api/chats/{chat_id}/messages"
    with api.http.stream("POST", url, json={"content": "oi"}):
        wait_until(lambda: llm.requests)
    wait_until(lambda: llm.disconnects == 1)
    assert api.messages(chat_id) == [("user", "oi")]
    assert "done" in api.send(chat_id)[-1]


def test_delete_while_generating(api: Api, llm: FakeLLM) -> None:
    gate = Gate()
    llm.queue([chunk("a"), gate, chunk("b"), DONE])
    chat_id = api.new_chat()
    url = f"/api/chats/{chat_id}"
    with api.http.stream("POST", f"{url}/messages", json={"content": "oi"}) as response:
        lines = response.iter_lines()
        next(lines)
        assert api.http.delete(url).status_code == 204
        gate.opened = True
        rest = [line for line in lines if line]
    assert len(rest) == 1 and '"error"' in rest[0]
    assert api.http.get(url).status_code == 404
