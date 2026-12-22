import asyncio
import dataclasses
import json
import logging
import threading
from collections.abc import AsyncIterator
from pathlib import Path

import pytest
from starlette.types import Message

from app.config import Settings
from app.main import Generation, GenerationResponse
from tests.conftest import API_KEY, Server, parse_events, wait_until
from tests.fake_llm import DONE, FakeLLM, Script, chunk, reply


def assert_failed(server: Server, chat_id: int, events: list[dict[str, object]]) -> None:
    assert "error" in events[-1]
    assert not any("done" in event for event in events)
    assert server.messages(chat_id) == [("user", "oi")]
    assert server.app.state.active == {}


def test_stream_format_headers_and_saved_reply(server: Server, llm: FakeLLM) -> None:
    llm.scripts = [reply("Olá ", "mundo")]
    chat_id = server.new_chat()
    response = server.client.post(f"/api/chats/{chat_id}/messages", json={"content": "oi"})
    assert response.headers["content-type"].startswith("text/event-stream")
    assert response.headers["cache-control"] == "no-cache"
    assert response.headers["x-accel-buffering"] == "no"
    saved = server.client.get(f"/api/chats/{chat_id}").json()["messages"][-1]
    assert parse_events(response.text) == [
        {"delta": "Olá "},
        {"delta": "mundo"},
        {"done": True, "message_id": saved["id"]},
    ]
    assert saved["content"] == "Olá mundo"


def test_parser_tolerates_variations(server: Server, llm: FakeLLM) -> None:
    text = "a\u2028b\u0085c é"
    encoded = chunk(text)
    cut = encoded.index("é".encode()) + 1  # no meio de um caractere UTF-8
    llm.scripts = [
        Script(
            [
                b": keep-alive\r\n\r\n",
                b'data: {"choices": []}\r\n\r\n',
                chunk(None, role="assistant", reasoning_content="SEGREDO"),
                b'data:{"choices":[{"delta":null}]}\n\n',
                encoded[:cut],
                encoded[cut:],
                chunk("!", reasoning_content="SEGREDO"),
                b'data: {"choices": [], "usage": {"total_tokens": 1}}\n\n',
                DONE,
            ],
            hang=True,  # [DONE] encerra sem esperar o upstream
        )
    ]
    chat_id = server.new_chat()
    events = server.send(chat_id)
    assert [e["delta"] for e in events[:-1]] == [text, "!"]
    assert events[-1]["done"]
    assert server.messages(chat_id)[-1] == ("assistant", text + "!")
    assert llm.scripts == []


def test_finish_reason_without_done_is_success(server: Server, llm: FakeLLM) -> None:
    llm.scripts = [Script([chunk("fim"), chunk(finish="stop")])]
    assert server.send(server.new_chat())[-1]["done"]


@pytest.mark.parametrize(
    "script",
    [
        Script([chunk("parcial")]),
        Script([chunk("parcial")], truncated=True),
        Script([chunk("parcial"), chunk(finish="insufficient_system_resource")]),
        Script([chunk("parcial"), b'data: {"error": {"message": "x"}}\n\n', DONE]),
        Script([chunk("parcial"), b"data: {quebrado\n\n", DONE]),
        Script([chunk("parcial"), b"data: [1]\n\n", DONE]),
        Script([chunk(None, reasoning_content="só raciocínio"), DONE]),
    ],
    ids=["eof", "truncado", "recursos", "erro", "json", "formato", "vazio"],
)
def test_failures_keep_only_user_message(server: Server, llm: FakeLLM, script: Script) -> None:
    llm.scripts = [script]
    chat_id = server.new_chat()
    assert_failed(server, chat_id, server.send(chat_id))
    assert len(llm.requests) == 1


@pytest.mark.parametrize("status", [429, 500, 503])
def test_retries_until_success(server: Server, llm: FakeLLM, status: int) -> None:
    llm.scripts = [Script(status=status), Script(status=status), reply("enfim")]
    chat_id = server.new_chat()
    assert server.send(chat_id)[-1]["done"]
    assert len(llm.requests) == 3


@pytest.mark.parametrize("status,calls", [(429, 3), (500, 3), (400, 1), (401, 1)])
def test_definitive_http_failure(server: Server, llm: FakeLLM, status: int, calls: int) -> None:
    llm.scripts = [Script(status=status) for _ in range(3)]
    chat_id = server.new_chat()
    assert_failed(server, chat_id, server.send(chat_id))
    assert len(llm.requests) == calls


@pytest.mark.parametrize(
    "base_url,key",
    [("http://127.0.0.1:1", API_KEY), ("", API_KEY), (None, "chave\ninválida")],
)
def test_errors_never_leak_key(
    settings: Settings, base_url: str | None, key: str, caplog: pytest.LogCaptureFixture
) -> None:
    changes = {"llm_api_key": key, "connect_timeout": 1.0}
    if base_url is not None:
        changes["llm_base_url"] = base_url
    server = Server(dataclasses.replace(settings, **changes))  # type: ignore[arg-type]
    try:
        chat_id = server.new_chat()
        with caplog.at_level(logging.DEBUG):
            events = server.send(chat_id)
        assert_failed(server, chat_id, events)
        for secret in (API_KEY, "chave"):
            assert secret not in json.dumps(events) + caplog.text
    finally:
        server.stop()
    for path in Path(settings.db_path).parent.iterdir():
        assert API_KEY.encode() not in path.read_bytes()


def test_busy_chat_is_409_and_others_run_in_parallel(server: Server, llm: FakeLLM) -> None:
    gate = threading.Event()
    llm.scripts = [Script([chunk("a"), gate, DONE])]
    busy, other = server.new_chat(), server.new_chat()
    url = f"/api/chats/{busy}/messages"
    with server.client.stream("POST", url, json={"content": "oi"}) as response:
        lines = response.iter_lines()
        assert json.loads(next(lines)[6:]) == {"delta": "a"}  # sai antes do fim
        assert server.client.post(url, json={"content": "outra"}).status_code == 409
        assert server.send(other)[-1]["done"]
        gate.set()
        for line in lines:
            if '"done"' in line:
                # Nova mensagem assim que lê done, com o stream anterior ainda aberto.
                assert server.send(busy, "seguinte")[-1]["done"]
    assert [c for _, c in server.messages(busy)] == ["oi", "a", "seguinte", "ok"]


def test_new_message_right_after_error(server: Server, llm: FakeLLM) -> None:
    llm.scripts = [Script(status=400)]
    chat_id = server.new_chat()
    assert "error" in server.send(chat_id)[-1]
    assert server.send(chat_id)[-1]["done"]


@pytest.mark.parametrize("parts", [[chunk("parcial")], []], ids=["no-meio", "antes"])
def test_disconnect_cancels_llm_and_releases_lock(
    server: Server, llm: FakeLLM, parts: list[bytes]
) -> None:
    script = Script(list(parts), hang=True)
    llm.scripts = [script]
    chat_id = server.new_chat()
    url = f"/api/chats/{chat_id}/messages"
    with server.client.stream("POST", url, json={"content": "oi"}) as response:
        assert script.started.wait(5)
        if parts:
            next(response.iter_lines())
    assert script.client_closed.wait(5)
    wait_until(lambda: not server.app.state.active)
    assert server.messages(chat_id) == [("user", "oi")]
    assert server.send(chat_id, "de novo")[-1]["done"]


def test_delete_during_generation(server: Server, llm: FakeLLM) -> None:
    script = Script([chunk("parcial")], hang=True)
    llm.scripts = [script]
    chat_id = server.new_chat()
    url = f"/api/chats/{chat_id}/messages"
    with server.client.stream("POST", url, json={"content": "oi"}) as response:
        lines = response.iter_lines()
        next(lines)
        assert server.client.delete(f"/api/chats/{chat_id}").status_code == 204
        rest = parse_events("\n".join(lines))
    assert list(rest[-1]) == ["error"]
    assert script.client_closed.wait(5)
    assert server.app.state.active == {}
    assert server.client.get(f"/api/chats/{chat_id}").status_code == 404
    db = server.app.state.db
    assert db.history(chat_id) == []


@pytest.mark.parametrize("fail_at", ["http.response.start", "http.response.body"])
def test_aborted_response_releases_only_its_own_lock(fail_at: str) -> None:
    async def events() -> AsyncIterator[str]:
        yield "data: {}\n\n"

    async def receive() -> Message:
        await asyncio.sleep(5)
        return {"type": "http.disconnect"}

    async def send(message: Message) -> None:
        if message["type"] == fail_at:
            raise OSError("cliente foi embora")

    async def run() -> None:
        active: dict[int, Generation] = {}
        old = Generation(active, 1)
        await GenerationResponse(old, events())({"type": "http"}, receive, send)
        assert active == {}
        new = Generation(active, 1)
        old.release()
        assert active == {1: new}

    asyncio.run(run())
