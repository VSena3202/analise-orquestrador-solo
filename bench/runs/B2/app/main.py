import re
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from typing import Annotated

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, Response
from fastapi.staticfiles import StaticFiles
from pydantic import AfterValidator, BaseModel, StrictStr
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.db import Chat, ChatDetail, Database
from app.generation import Generation, GenerationResponse
from app.llm import TIMEOUT
from app.settings import Settings

MAX_CONTENT = 4000
MAX_ID = 2**63 - 1
NOT_FOUND = "Chat não encontrado."
SECURITY_HEADERS = [
    (b"content-security-policy", b"default-src 'self'; frame-ancestors 'none'; base-uri 'none'"),
    (b"x-content-type-options", b"nosniff"),
]


def _valid_text(value: str) -> str:
    if not value.strip():
        raise ValueError("texto vazio")
    value.encode("utf-8")  # surrogates isolados levantam UnicodeEncodeError (ValueError)
    return value


def _valid_content(value: str) -> str:
    if len(value) > MAX_CONTENT:
        raise ValueError("texto longo demais")
    return value


Text = Annotated[StrictStr, AfterValidator(_valid_text)]


class NewChat(BaseModel):
    title: Text


class NewMessage(BaseModel):
    content: Annotated[Text, AfterValidator(_valid_content)]


async def parse_chat_id(chat_id: str) -> int:
    if not re.fullmatch(r"[0-9]{1,19}", chat_id) or int(chat_id) > MAX_ID:
        raise HTTPException(404, NOT_FOUND)
    return int(chat_id)


ChatId = Annotated[int, Depends(parse_chat_id)]


class SecurityHeaders:
    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        async def send_with_headers(message: Message) -> None:
            if message["type"] == "http.response.start":
                message = {**message, "headers": [*message["headers"], *SECURITY_HEADERS]}
            await send(message)

        await self.app(scope, receive, send_with_headers if scope["type"] == "http" else send)


def create_app(settings: Settings | None = None) -> FastAPI:
    settings = settings or Settings.from_env()
    db = Database(settings.db_path)
    # Reservas em memória: acessadas só no event loop, sem await entre checar e reservar.
    running: dict[int, Generation] = {}

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        db.init()
        limits = httpx.Limits(max_connections=None)
        async with httpx.AsyncClient(timeout=TIMEOUT, limits=limits) as client:
            app.state.client = client
            yield

    app = FastAPI(lifespan=lifespan)
    app.add_middleware(SecurityHeaders)

    @app.exception_handler(RequestValidationError)
    async def invalid_request(request: Request, exc: RequestValidationError) -> JSONResponse:
        return JSONResponse({"detail": "Dados inválidos."}, status_code=422)

    @app.post("/api/chats", status_code=201)
    async def create_chat(body: NewChat) -> Chat:
        return db.create_chat(body.title)

    @app.get("/api/chats")
    async def list_chats() -> list[Chat]:
        return db.list_chats()

    @app.get("/api/chats/{chat_id}")
    async def get_chat(chat_id: ChatId) -> ChatDetail:
        chat = db.get_chat(chat_id)
        if chat is None:
            raise HTTPException(404, NOT_FOUND)
        return chat

    @app.delete("/api/chats/{chat_id}", status_code=204)
    async def delete_chat(chat_id: ChatId) -> Response:
        if not db.delete_chat(chat_id):
            raise HTTPException(404, NOT_FOUND)
        if generation := running.get(chat_id):
            generation.cancel_deleted()
        return Response(status_code=204)

    @app.post("/api/chats/{chat_id}/messages", response_class=GenerationResponse)
    async def post_message(chat_id: ChatId, body: NewMessage, request: Request) -> Response:
        if db.get_chat(chat_id) is None:
            raise HTTPException(404, NOT_FOUND)
        if chat_id in running:
            raise HTTPException(409, "Este chat ainda está gerando uma resposta.")
        running[chat_id] = Generation()
        try:
            db.add_message(chat_id, "user", body.content)
            chat = db.get_chat(chat_id)
            assert chat is not None
            history = [{"role": m["role"], "content": m["content"]} for m in chat["messages"]]
            return GenerationResponse(
                chat_id, history, running, db, request.app.state.client, settings
            )
        except BaseException:
            del running[chat_id]
            raise

    @app.get("/")
    async def index() -> FileResponse:
        return FileResponse(settings.static_dir / "index.html")

    app.mount("/static", StaticFiles(directory=settings.static_dir, check_dir=False))
    return app


app = create_app()
