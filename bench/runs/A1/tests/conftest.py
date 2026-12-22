import asyncio
import json
import socket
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


@contextmanager
def serve(app: FastAPI) -> Iterator[str]:
    """Servidor HTTP real em uma thread: exercita streaming e desconexões de verdade."""
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    server = uvicorn.Server(
        uvicorn.Config(app, log_level="warning", timeout_graceful_shutdown=1)
    )
    thread = threading.Thread(target=server.run, kwargs={"sockets": [sock]})
    thread.start()
    try:
        while not server.started:
            assert thread.is_alive()
            time.sleep(0.01)
        yield f"http://127.0.0.1:{sock.getsockname()[1]}"
    finally:
        server.should_exit = True
        thread.join()


def chunk(content: str | None = None, finish: str | None = None, **delta: Any) -> str:
    event = {"choices": [{"delta": {"content": content, **delta}, "finish_reason": finish}]}
    return f"data: {json.dumps(event, ensure_ascii=False)}\n\n"


DONE = "data: [DONE]\n\n"


class Gate:
    """Pausa a resposta do LLM falso até o teste liberar."""

    def __init__(self) -> None:
        self.opened = False


class Drop:
    """Derruba a conexão no meio da resposta."""


Step = str | bytes | Gate | Drop


class FakeLLM:
    def __init__(self) -> None:
        self.requests: list[dict[str, Any]] = []
        self.auth: list[str | None] = []
        self.replies: list[int | list[Step]] = []
        self.disconnects = 0
        self.app = FastAPI()
        self.app.post("/v1/chat/completions")(self.complete)

    def queue(self, *replies: int | list[Step]) -> None:
        self.replies.extend(replies)

    async def complete(self, request: Request) -> Response:
        self.requests.append(await request.json())
        self.auth.append(request.headers.get("authorization"))
        reply = self.replies.pop(0) if self.replies else [chunk("ok"), chunk(finish="stop"), DONE]
        if isinstance(reply, int):
            return Response("detalhe interno", status_code=reply)

        async def body() -> AsyncIterator[str | bytes]:
            try:
                for step in reply:
                    if isinstance(step, Gate):
                        # Aberto por outra thread, onde asyncio.Event não serve.
                        while not step.opened:  # noqa: ASYNC110
                            await asyncio.sleep(0.01)
                    elif isinstance(step, Drop):
                        raise ConnectionResetError
                    else:
                        yield step
            except asyncio.CancelledError:
                self.disconnects += 1
                raise

        return StreamingResponse(body(), media_type="text/event-stream")


class Api:
    def __init__(self, client: httpx.Client) -> None:
        self.http = client

    def new_chat(self, title: str = "chat") -> int:
        response = self.http.post("/api/chats", json={"title": title})
        assert response.status_code == 201
        chat_id = response.json()["id"]
        assert isinstance(chat_id, int)
        return chat_id

    def send(self, chat_id: int, content: str = "oi") -> list[dict[str, Any]]:
        response = self.http.post(f"/api/chats/{chat_id}/messages", json={"content": content})
        assert response.status_code == 200, response.text
        assert response.headers["content-type"].startswith("text/event-stream")
        return [json.loads(e.removeprefix("data: ")) for e in response.text.split("\n\n") if e]

    def messages(self, chat_id: int) -> list[tuple[str, str]]:
        body = self.http.get(f"/api/chats/{chat_id}").json()
        return [(m["role"], m["content"]) for m in body["messages"]]


@pytest.fixture
def llm() -> FakeLLM:
    return FakeLLM()


@pytest.fixture
def start(llm: FakeLLM, tmp_path: Path) -> Iterator[Callable[[], Any]]:
    """Sobe o app; chamado de novo após sair do contexto, equivale a um reinício."""
    with serve(llm.app) as llm_url:
        settings = Settings(
            db_path=str(tmp_path / "dados" / "chat.db"),
            llm_base_url=f"{llm_url}/v1/",
            llm_api_key="chave-secreta",
            llm_model="modelo",
            retry_delay=0.01,
        )

        @contextmanager
        def run() -> Iterator[Api]:
            with serve(create_app(settings)) as url, httpx.Client(base_url=url) as client:
                yield Api(client)

        yield run


@pytest.fixture
def api(start: Callable[[], Any]) -> Iterator[Api]:
    with start() as running:
        yield running
