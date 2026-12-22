"""Servidores HTTP reais (uvicorn em thread) para o app e para um LLM falso."""

import asyncio
import json
import socket
import threading
import time
from collections.abc import Awaitable, Callable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import httpx
import pytest
import uvicorn
from starlette.types import ASGIApp, Receive, Scope, Send

from app.main import create_app

API_KEY = "sk-chave-secreta-de-teste"


def wait_until(condition: Callable[[], object], timeout: float = 5) -> None:
    deadline = time.monotonic() + timeout
    while not condition():
        assert time.monotonic() < deadline, "tempo esgotado"
        time.sleep(0.01)


@contextmanager
def serve(app: ASGIApp) -> Iterator[str]:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    server = uvicorn.Server(uvicorn.Config(app, log_level="critical", timeout_graceful_shutdown=1))
    thread = threading.Thread(target=server.run, args=([sock],), daemon=True)
    thread.start()
    try:
        wait_until(lambda: server.started)
        yield f"http://127.0.0.1:{sock.getsockname()[1]}"
    finally:
        server.should_exit = True
        thread.join(10)
        sock.close()


def chunk(content: str | None = None, finish: str | None = None, **delta: Any) -> bytes:
    if content is not None:
        delta["content"] = content
    event = {"choices": [{"delta": delta, "finish_reason": finish}]}
    return f"data: {json.dumps(event, ensure_ascii=False)}\n\n".encode()


DONE = b"data: [DONE]\n\n"

# Passos de uma resposta: bytes a enviar, Event a aguardar ou "drop" para derrubar a conexão.
Step = bytes | threading.Event | str


class FakeLLM:
    def __init__(self) -> None:
        self.url = ""
        self.requests: list[dict[str, Any]] = []
        self.plans: list[tuple[int, list[Step]]] = []
        self.disconnected = threading.Event()
        self.hang_on: str | None = None  # conteúdo que deixa o LLM sem responder

    def reply(self, *steps: Step, status: int = 200) -> None:
        self.plans.append((status, list(steps)))

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            return
        body = b""
        more = True
        while more:
            message = await receive()
            body += message["body"]
            more = message.get("more_body", False)
        self.requests.append(
            {
                "path": scope["path"],
                "authorization": dict(scope["headers"]).get(b"authorization", b"").decode(),
                "body": json.loads(body),
            }
        )
        steps: list[Step]
        if self.requests[-1]["body"]["messages"][-1]["content"] == self.hang_on:
            status, steps = 200, list[Step]([threading.Event()])
        else:
            status, steps = (
                self.plans.pop(0) if self.plans else (200, list[Step]([chunk("ok"), DONE]))
            )

        async def watch() -> None:
            await receive()
            self.disconnected.set()

        watcher: Awaitable[None] = asyncio.ensure_future(watch())
        await send({"type": "http.response.start", "status": status, "headers": []})
        for step in steps:
            if isinstance(step, bytes):
                await send({"type": "http.response.body", "body": step, "more_body": True})
                await asyncio.sleep(0.005)
            elif isinstance(step, threading.Event):
                while not step.is_set() and not self.disconnected.is_set():  # noqa: ASYNC110
                    await asyncio.sleep(0.01)
            else:
                raise RuntimeError("queda simulada")
        await send({"type": "http.response.body", "body": b""})
        assert isinstance(watcher, asyncio.Future)
        watcher.cancel()


@pytest.fixture
def llm() -> Iterator[FakeLLM]:
    fake = FakeLLM()
    with serve(fake) as url:
        fake.url = url
        yield fake


@pytest.fixture
def env(llm: FakeLLM, tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> Path:
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("NO_PROXY", "127.0.0.1")
    monkeypatch.setenv("LLM_BASE_URL", llm.url + "/v1/")
    monkeypatch.setenv("LLM_API_KEY", API_KEY)
    monkeypatch.setenv("LLM_MODEL", "modelo-teste")
    monkeypatch.setenv("DB_PATH", str(tmp_path / "sub" / "dir" / "chat.db"))
    (tmp_path / "static").mkdir()
    (tmp_path / "static" / "index.html").write_text("<p>ok</p>", encoding="utf-8")
    return tmp_path


@contextmanager
def running_app(tmp_path: Path) -> Iterator[httpx.Client]:
    app = create_app(retry_delays=(0.01, 0.02), static_dir=tmp_path / "static")
    with serve(app) as url, httpx.Client(base_url=url, timeout=10, trust_env=False) as client:
        yield client


@pytest.fixture
def client(env: Path) -> Iterator[httpx.Client]:
    with running_app(env) as http:
        yield http
