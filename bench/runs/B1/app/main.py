"""API HTTP do chat."""

import os
from collections.abc import AsyncIterator, Sequence
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Any

import httpx
from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, field_validator

from .db import Database, Row
from .generation import Generation, SSEResponse
from .llm import TIMEOUT, LLMConfig

STATIC_DIR = Path(__file__).resolve().parent.parent / "static"
CSP = {"Content-Security-Policy": "default-src 'self'"}
MAX_ID = 2**63 - 1
MAX_CONTENT = 4000


def _check_text(value: str) -> str:
    if not value.strip():
        raise ValueError("texto vazio")
    value.encode()  # surrogates isolados levantam UnicodeEncodeError (um ValueError)
    return value


class ChatIn(BaseModel):
    title: str

    _title = field_validator("title")(_check_text)


class MessageIn(BaseModel):
    content: str

    _content = field_validator("content")(_check_text)

    @field_validator("content")
    @classmethod
    def _length(cls, value: str) -> str:
        if len(value) > MAX_CONTENT:
            raise ValueError("texto longo demais")
        return value


def _not_found() -> HTTPException:
    return HTTPException(404, "Chat não encontrado")


def _chat_id(raw: str) -> int:
    if len(raw) <= 19 and raw.isascii() and raw.isdigit() and int(raw) <= MAX_ID:
        return int(raw)
    raise _not_found()


class _Static(StaticFiles):
    def file_response(self, *args: Any, **kwargs: Any) -> Response:
        response = super().file_response(*args, **kwargs)
        response.headers.update(CSP)
        return response


def create_app(
    retry_delays: Sequence[float] = (0.3, 0.6), static_dir: Path = STATIC_DIR
) -> FastAPI:
    config = LLMConfig(
        base_url=os.environ.get("LLM_BASE_URL", ""),
        api_key=os.environ.get("LLM_API_KEY", ""),
        model=os.environ.get("LLM_MODEL", ""),
        retry_delays=retry_delays,
    )
    db_path = os.environ.get("DB_PATH") or "./chat.db"
    active: dict[int, Generation] = {}
    db: Database
    client: httpx.AsyncClient

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        nonlocal db, client
        db = Database(db_path)
        async with httpx.AsyncClient(timeout=TIMEOUT) as client:
            try:
                yield
            finally:
                for generation in list(active.values()):
                    generation.cancel()
                db.close()

    app = FastAPI(lifespan=lifespan)

    @app.exception_handler(RequestValidationError)
    async def invalid(_: Request, __: RequestValidationError) -> JSONResponse:
        # Não ecoa a entrada: ela pode não ser serializável.
        return JSONResponse({"detail": "Requisição inválida"}, status_code=422)

    @app.post("/api/chats", status_code=201)
    async def create_chat(body: ChatIn) -> Row:
        return await db.run(db.create_chat, body.title)

    @app.get("/api/chats")
    async def list_chats() -> list[Row]:
        return await db.run(db.list_chats)

    @app.get("/api/chats/{chat_id}")
    async def get_chat(chat_id: str) -> Row:
        chat = await db.run(db.get_chat, _chat_id(chat_id))
        if chat is None:
            raise _not_found()
        return chat

    @app.delete("/api/chats/{chat_id}", status_code=204, response_class=Response)
    async def delete_chat(chat_id: str) -> None:
        key = _chat_id(chat_id)
        if not await db.run(db.delete_chat, key):
            raise _not_found()
        if generation := active.get(key):
            generation.deleted = True
            generation.cancel()

    @app.post("/api/chats/{chat_id}/messages", response_model=None)
    async def send_message(chat_id: str, body: MessageIn) -> SSEResponse:
        key = _chat_id(chat_id)
        # Sem await entre checar e reservar: atômico no event loop.
        if key in active:
            raise HTTPException(409, "Este chat já está gerando uma resposta")
        generation = Generation(active, key)
        try:
            history = await db.run(db.add_user_message, key, body.content)
            if history is None:
                raise _not_found()
            generation.start(db, client, config, history)
        except BaseException:
            generation.release()
            raise
        return SSEResponse(generation)

    @app.get("/")
    async def index() -> FileResponse:
        return FileResponse(static_dir / "index.html", headers=CSP)

    app.mount("/static", _Static(directory=static_dir, check_dir=False), name="static")
    return app
