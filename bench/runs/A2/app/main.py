import json
import logging
from collections.abc import AsyncGenerator, AsyncIterator, Awaitable, Callable
from contextlib import aclosing, asynccontextmanager
from pathlib import Path as FilePath
from typing import Annotated, Any

import httpx
from fastapi import FastAPI, HTTPException, Path, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import AfterValidator, BaseModel, Field
from starlette.types import Receive, Scope, Send

from app.config import Settings
from app.llm import LLMError, stream_reply
from app.store import Row, Store

logger = logging.getLogger("uvicorn.error")

STATIC = FilePath(__file__).parent / "static"
MAX_CONTENT = 4000
MAX_SQLITE_INT = 2**63 - 1
CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
    "img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)


def _valid_text(value: str) -> str:
    if not value.strip():
        raise ValueError("não pode ser vazio")
    if any("\ud800" <= char <= "\udfff" for char in value):
        raise ValueError("contém Unicode inválido")
    return value


Text = Annotated[str, AfterValidator(_valid_text)]
ChatId = Annotated[int, Path()]


class ChatIn(BaseModel):
    title: Text


class MessageIn(BaseModel):
    content: Annotated[Text, Field(max_length=MAX_CONTENT)]


class Generations:
    """Chats com resposta em andamento (o servidor usa um único processo)."""

    def __init__(self) -> None:
        self._active: dict[int, object] = {}

    def start(self, chat_id: int) -> Callable[[], None] | None:
        """Reserva o chat e devolve a função que o libera, ou None se ocupado."""
        if chat_id in self._active:
            return None
        token = object()
        self._active[chat_id] = token

        def release() -> None:
            # Pode ser chamada de novo sem liberar uma geração mais nova.
            if self._active.get(chat_id) is token:
                del self._active[chat_id]

        return release


class GenerationResponse(StreamingResponse):
    """SSE que sempre libera o chat, mesmo se o cliente sair antes do início."""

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
            await self._events.aclose()


def _sse(event: dict[str, Any]) -> str:
    return f"data: {json.dumps(event)}\n\n"


def _join(parts: list[str]) -> str:
    """Junta os trechos, recompondo pares substitutos divididos entre eles."""
    return "".join(parts).encode("utf-16", "surrogatepass").decode("utf-16", "replace")


def create_app(settings: Settings | None = None) -> FastAPI:
    config = settings or Settings.from_env()
    store = Store(config.db_path)
    generations = Generations()
    client = httpx.AsyncClient(timeout=httpx.Timeout(120, connect=10))

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        async with client:
            yield

    app = FastAPI(title="Chat LLM", lifespan=lifespan)

    @app.exception_handler(RequestValidationError)
    async def invalid_request(_: Request, exc: RequestValidationError) -> JSONResponse:
        # Sem devolver a entrada, que pode nem ser codificável em UTF-8.
        detail = [{"loc": e["loc"], "msg": e["msg"], "type": e["type"]} for e in exc.errors()]
        return JSONResponse({"detail": detail}, status_code=422)

    @app.middleware("http")
    async def security_headers(
        request: Request, call_next: Callable[[Request], Awaitable[Response]]
    ) -> Response:
        response = await call_next(request)
        if not request.url.path.startswith(("/docs", "/redoc")):
            response.headers["Content-Security-Policy"] = CSP
        response.headers["X-Content-Type-Options"] = "nosniff"
        return response

    def find_chat(chat_id: int) -> Row:
        chat = store.get_chat(chat_id) if abs(chat_id) <= MAX_SQLITE_INT else None
        if chat is None:
            raise HTTPException(404, "Chat não encontrado.")
        return chat

    async def generate(
        chat_id: int, history: list[dict[str, Any]], release: Callable[[], None]
    ) -> AsyncGenerator[str]:
        parts: list[str] = []
        try:
            async with aclosing(stream_reply(client, config, history)) as deltas:
                async for delta in deltas:
                    parts.append(delta)
                    yield _sse({"delta": delta})
            if not parts:
                raise LLMError("O LLM devolveu uma resposta vazia.")
            message_id = store.add_message(chat_id, "assistant", _join(parts))
            if message_id is None:
                raise LLMError("O chat foi apagado durante a resposta.")
            final: dict[str, Any] = {"done": True, "message_id": message_id}
        except LLMError as exc:
            final = {"error": str(exc)}
        except Exception:
            logger.exception("Erro inesperado ao gerar resposta")
            final = {"error": "Erro interno ao gerar a resposta."}
        # Libera antes do evento final: o cliente pode responder assim que o receber.
        release()
        yield _sse(final)

    @app.post("/api/chats", status_code=201)
    def create_chat(body: ChatIn) -> Row:
        return store.create_chat(body.title)

    @app.get("/api/chats")
    def list_chats() -> list[Row]:
        return store.list_chats()

    @app.get("/api/chats/{chat_id}")
    def get_chat(chat_id: ChatId) -> Row:
        return find_chat(chat_id)

    @app.delete("/api/chats/{chat_id}", status_code=204)
    def delete_chat(chat_id: ChatId) -> None:
        find_chat(chat_id)
        store.delete_chat(chat_id)

    @app.post("/api/chats/{chat_id}/messages", response_class=StreamingResponse)
    async def send_message(chat_id: ChatId, body: MessageIn) -> Response:
        find_chat(chat_id)
        release = generations.start(chat_id)
        if release is None:
            raise HTTPException(409, "Este chat ainda está gerando uma resposta.")
        try:
            store.add_message(chat_id, "user", body.content)
            messages = find_chat(chat_id)["messages"]
            history = [{"role": m["role"], "content": m["content"]} for m in messages]
        except BaseException:
            release()
            raise
        return GenerationResponse(generate(chat_id, history, release), release)

    @app.get("/", include_in_schema=False)
    def index() -> FileResponse:
        return FileResponse(STATIC / "index.html")

    app.mount("/static", StaticFiles(directory=STATIC), name="static")
    return app
