import json
import logging
from collections.abc import AsyncGenerator, AsyncIterator, Callable
from contextlib import aclosing, asynccontextmanager
from pathlib import Path
from typing import Annotated, Any

import anyio
import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import AfterValidator, BaseModel, Field
from starlette.types import Receive, Scope, Send

from .config import Settings
from .db import Database
from .llm import LLMError, stream_completion

logger = logging.getLogger(__name__)

STATIC_DIR = Path(__file__).parent / "static"
MAX_CONTENT = 4000
MAX_SQLITE_INT = 2**63 - 1
CSP = "default-src 'self'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'"


def _valid_text(value: str) -> str:
    try:
        value.encode()
    except UnicodeEncodeError:  # substituto solto, que o SQLite recusaria
        raise ValueError("contém Unicode inválido") from None
    if not value.strip():
        raise ValueError("não pode ser vazio")
    return value


class ChatIn(BaseModel):
    title: Annotated[str, AfterValidator(_valid_text)]


class MessageIn(BaseModel):
    content: Annotated[str, Field(max_length=MAX_CONTENT), AfterValidator(_valid_text)]


class GenerationResponse(StreamingResponse):
    """SSE que sempre encerra a geração, mesmo se o cliente sair antes do primeiro byte."""

    def __init__(self, events: AsyncGenerator[str], release: Callable[[], None]) -> None:
        super().__init__(
            events,
            media_type="text/event-stream",
            headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
        )
        self._events = events
        self._release = release

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        try:
            await super().__call__(scope, receive, send)
        finally:
            self._release()
            with anyio.CancelScope(shield=True):
                await self._events.aclose()


def _sse(event: dict[str, Any]) -> str:
    return f"data: {json.dumps(event)}\n\n"


def _join(parts: list[str]) -> str:
    # Junta pares substitutos que o LLM tenha dividido entre trechos (emoji, por
    # exemplo); o SQLite recusa substitutos soltos.
    return "".join(parts).encode("utf-16", "surrogatepass").decode("utf-16", "replace")


def create_app(settings: Settings | None = None) -> FastAPI:
    config = settings or Settings.from_env()
    db = Database(config.db_path)
    client = httpx.AsyncClient(
        timeout=httpx.Timeout(60, connect=10), limits=httpx.Limits(max_connections=None)
    )
    # Chats gerando resposta. O valor identifica o dono, para que uma geração
    # antiga nunca libere a trava de uma mais nova.
    generating: dict[int, object] = {}

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        async with client:
            yield

    app = FastAPI(title="Chat", lifespan=lifespan)

    @app.exception_handler(RequestValidationError)
    async def invalid_request(_: Request, exc: RequestValidationError) -> JSONResponse:
        # Sem ecoar a entrada: ela pode conter valores não serializáveis.
        detail = [{key: error[key] for key in ("type", "loc", "msg")} for error in exc.errors()]
        return JSONResponse({"detail": detail}, status_code=422)

    async def existing_chat(chat_id: str) -> dict[str, Any]:
        number = int(chat_id) if chat_id.isascii() and chat_id.isdigit() else 0
        chat = db.get_chat(number) if number <= MAX_SQLITE_INT else None
        if chat is None:
            raise HTTPException(404, "Chat não encontrado")
        return chat

    Chat = Annotated[dict[str, Any], Depends(existing_chat)]

    @app.post("/api/chats", status_code=201)
    async def create_chat(body: ChatIn) -> dict[str, Any]:
        return db.create_chat(body.title)

    @app.get("/api/chats")
    async def list_chats() -> list[dict[str, Any]]:
        return db.list_chats()

    @app.get("/api/chats/{chat_id}")
    async def get_chat(chat: Chat) -> dict[str, Any]:
        return {**chat, "messages": db.list_messages(chat["id"])}

    @app.delete("/api/chats/{chat_id}", status_code=204)
    async def delete_chat(chat: Chat) -> None:
        db.delete_chat(chat["id"])

    async def generate(chat_id: int, release: Callable[[], None]) -> AsyncGenerator[str]:
        parts: list[str] = []
        try:
            history = [
                {"role": m["role"], "content": m["content"]} for m in db.list_messages(chat_id)
            ]
            async with aclosing(stream_completion(client, config, history)) as deltas:
                async for delta in deltas:
                    parts.append(delta)
                    yield _sse({"delta": delta})
            if not parts:
                raise LLMError("O modelo devolveu uma resposta vazia.")
            message_id = db.add_message(chat_id, "assistant", _join(parts))
            if message_id is None:
                raise LLMError("O chat foi apagado durante a resposta.")
            final: dict[str, Any] = {"done": True, "message_id": message_id}
        except LLMError as exc:
            final = {"error": str(exc)}
        except Exception:
            logger.exception("Erro inesperado ao gerar resposta")
            final = {"error": "Erro interno ao gerar a resposta."}
        # Libera antes do evento final: ao recebê-lo, o cliente já pode enviar outra.
        release()
        yield _sse(final)

    @app.post("/api/chats/{chat_id}/messages")
    async def send_message(chat: Chat, body: MessageIn) -> StreamingResponse:
        chat_id: int = chat["id"]
        if chat_id in generating:
            raise HTTPException(409, "Este chat ainda está gerando uma resposta")
        token = object()
        generating[chat_id] = token

        def release() -> None:
            if generating.get(chat_id) is token:
                del generating[chat_id]

        try:
            if db.add_message(chat_id, "user", body.content) is None:
                raise HTTPException(404, "Chat não encontrado")
        except BaseException:
            release()
            raise
        return GenerationResponse(generate(chat_id, release), release)

    @app.get("/", include_in_schema=False)
    async def index() -> FileResponse:
        return FileResponse(
            STATIC_DIR / "index.html",
            headers={"Content-Security-Policy": CSP, "Cache-Control": "no-cache"},
        )

    app.mount("/static", StaticFiles(directory=STATIC_DIR), name="static")
    return app
