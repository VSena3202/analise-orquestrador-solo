import asyncio
import json
import threading
import time
from collections.abc import AsyncIterator, Iterator
from contextlib import contextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

import httpx
import pytest
import uvicorn
from fastapi import FastAPI, Request, Response
from fastapi.responses import StreamingResponse

from app.config import Settings
from app.main import create_app


@contextmanager
def serve(app: FastAPI) -> Iterator[str]:
    """Sobe um servidor real: o TestClient não entrega streaming de verdade."""
    server = uvicorn.Server(
        uvicorn.Config(app, port=0, log_level="warning", timeout_graceful_shutdown=1)
    )
    thread = threading.Thread(target=server.run)
    thread.start()
    try:
        deadline = time.monotonic() + 10
        while not server.started:
            assert thread.is_alive() and time.monotonic() < deadline
            time.sleep(0.01)
        yield f"http://127.0.0.1:{server.servers[0].sockets[0].getsockname()[1]}"
    finally:
        server.should_exit = True
        thread.join()


def chunk(content: str | None = None, **delta: Any) -> str:
    event = {"choices": [{"index": 0, "delta": {"content": content, **delta}}]}
    return f"data: {json.dumps(event, ensure_ascii=False)}\n\n"


DONE = "data: [DONE]\n\n"
WAIT = "<espera o teste liberar>"
DROP = "<derruba a conexão>"


@dataclass
class FakeLLM:
    """Cada requisição consome um item do roteiro: um status ou trechos SSE."""

    script: list[int | list[str]] = field(default_factory=list)
    requests: list[dict[str, Any]] = field(default_factory=list)
    auth: list[str | None] = field(default_factory=list)
    gate: threading.Event = field(default_factory=threading.Event)
    url: str = ""

    def app(self) -> FastAPI:
        app = FastAPI()

        @app.post("/v1/chat/completions")
        async def completions(request: Request) -> Response:
            self.requests.append(await request.json())
            self.auth.append(request.headers.get("authorization"))
            step = self.script.pop(0) if self.script else [chunk("ok"), DONE]
            if isinstance(step, int):
                return Response("segredo interno", status_code=step)
            return StreamingResponse(self._play(step), media_type="text/event-stream")

        return app

    async def _play(self, parts: list[str]) -> AsyncIterator[bytes]:
        for part in parts:
            if part == WAIT:
                while not self.gate.is_set():  # noqa: ASYNC110 (o teste roda em outra thread)
                    await asyncio.sleep(0.01)
            elif part == DROP:
                raise ConnectionError("queda simulada")
            else:
                yield part.encode()


@pytest.fixture
def llm() -> Iterator[FakeLLM]:
    fake = FakeLLM()
    with serve(fake.app()) as url:
        fake.url = f"{url}/v1"
        yield fake
        fake.gate.set()


@pytest.fixture
def settings(tmp_path: Path, llm: FakeLLM) -> Settings:
    return Settings(
        db_path=str(tmp_path / "sub" / "chat.db"),
        llm_base_url=llm.url,
        llm_model="modelo-falso",
        llm_api_key="chave-falsa",
        retry_delay=0.01,
    )


@pytest.fixture
def api(settings: Settings) -> Iterator[httpx.Client]:
    with serve(create_app(settings)) as url, httpx.Client(base_url=url, timeout=10) as client:
        yield client
