"""App e LLM falso rodando em servidores reais, para exercitar streaming e concorrência."""

import asyncio
import json
import threading
import time
from collections.abc import AsyncIterator, Callable, Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

import httpx
import pytest
import uvicorn
from fastapi import FastAPI, Request
from fastapi.responses import Response, StreamingResponse

from app.config import Settings
from app.main import create_app

DONE = b"data: [DONE]\n\n"


def chunk(content: str | None = None, **delta: Any) -> bytes:
    return (
        b"data: "
        + json.dumps({"choices": [{"delta": {"content": content, **delta}}]}).encode()
        + b"\n\n"
    )


class FakeLLM:
    """Cada requisição consome um roteiro: um status HTTP ou uma lista de passos.

    Passos: bytes são enviados; um Event faz esperar; uma exceção derruba a conexão.
    """

    def __init__(self) -> None:
        self.requests: list[dict[str, Any]] = []
        self.headers: list[dict[str, str]] = []
        self.scripts: list[int | list[Any]] = []
        self.closed = threading.Event()
        self.app = FastAPI()
        self.app.post("/v1/chat/completions", response_model=None)(self._complete)

    async def _complete(self, request: Request) -> Response:
        self.requests.append(await request.json())
        self.headers.append(dict(request.headers))
        script = self.scripts.pop(0) if self.scripts else [chunk("Olá"), chunk("!"), DONE]
        if isinstance(script, int):
            return Response(status_code=script)
        return StreamingResponse(self._play(script), media_type="text/event-stream")

    async def _play(self, steps: list[Any]) -> AsyncIterator[bytes]:
        try:
            for step in steps:
                if isinstance(step, threading.Event):
                    while not step.is_set():  # noqa: ASYNC110 (Event de outra thread)
                        await asyncio.sleep(0.01)
                elif isinstance(step, Exception):
                    raise step
                else:
                    yield step
        finally:
            self.closed.set()


@contextmanager
def serve(app: FastAPI) -> Iterator[str]:
    server = uvicorn.Server(
        uvicorn.Config(app, port=0, log_level="critical", timeout_graceful_shutdown=1)
    )
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()
    wait_until(lambda: server.started)
    try:
        yield f"http://127.0.0.1:{server.servers[0].sockets[0].getsockname()[1]}"
    finally:
        server.should_exit = True
        thread.join(10)


def wait_until(condition: Callable[[], bool], timeout: float = 10) -> None:
    deadline = time.monotonic() + timeout
    while not condition():
        assert time.monotonic() < deadline, "tempo esgotado"
        time.sleep(0.01)


@pytest.fixture
def llm() -> FakeLLM:
    return FakeLLM()


@pytest.fixture
def settings(llm: FakeLLM, tmp_path: Path) -> Iterator[Settings]:
    with serve(llm.app) as url:
        yield Settings(
            db_path=str(tmp_path / "data" / "chat.db"),
            llm_base_url=f"{url}/v1",
            llm_model="fake",
            llm_api_key="segredo",
            retry_delays=(0.01, 0.01),
        )


@pytest.fixture
def api(settings: Settings) -> Iterator[httpx.Client]:
    with serve(create_app(settings)) as url, httpx.Client(base_url=url, timeout=15) as client:
        yield client
