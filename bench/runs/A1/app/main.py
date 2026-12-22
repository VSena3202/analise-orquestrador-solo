import json
import logging
from collections.abc import AsyncGenerator, AsyncIterator, Callable
from contextlib import aclosing, asynccontextmanager
from pathlib import Path
from typing import Annotated, Any

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import AfterValidator, BaseModel, Field
from starlette.types import Receive, Scope, Send

from app.config import Settings
from app.db import Database
from app.llm import LLMError, stream_reply

STATIC = Path(__file__).parent / "static"
MAX_CONTENT = 4000
CSP = (
    "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; "
    "img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'"
)
logger = logging.getLogger("uvicorn.error")


def _valid_text(value: str) -> str:
    if not value.strip():
        raise ValueError("não pode ser vazio")
    value.encode()  # um substituto isolado (\ud800) não é texto válido; o erro é um ValueError
    return value


class NewChat(BaseModel):
    title: Annotated[str, AfterValidator(_valid_text)]


class NewMessage(BaseModel):
    content: Annotated[str, Field(max_length=MAX_CONTENT), AfterValidator(_valid_text)]


async def _chat_id(chat_id: str) -> int:
    # Um id malformado, ou grande demais para o SQLite, é apenas um chat inexistente.
    if chat_id.isascii() and chat_id.isdigit() and len(chat_id) <= 18:
        return int(chat_id)
    raise HTTPException(404, "Chat não encontrado.")


ChatId = Annotated[int, Depends(_chat_id)]


class EventStream(StreamingResponse):
    """SSE que sempre libera o chat, mesmo que o cliente se desconecte."""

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


def create_app(settings: Settings | None = None) -> FastAPI:
    config = settings or Settings.from_env()
    db = Database(config.db_path)
    client = httpx.AsyncClient(timeout=httpx.Timeout(60, connect=10))
    # Chats gerando agora. O valor identifica a geração, para que uma que já
    # terminou não libere o chat ocupado pela seguinte.
    active: dict[int, object] = {}

    @asynccontextmanager
    async def lifespan(_: FastAPI) -> AsyncIterator[None]:
        yield
        await client.aclose()
        db.close()

    app = FastAPI(title="Chat", lifespan=lifespan)

    @app.exception_handler(RequestValidationError)
    async def invalid(_: Request, exc: RequestValidationError) -> JSONResponse:
        # Sem devolver a entrada, que pode nem ser serializável (ex.: "\ud800", NaN).
        errors = [{key: error[key] for key in ("type", "loc", "msg")} for error in exc.errors()]
        return JSONResponse({"detail": errors}, 422)

    def require_chat(chat_id: int) -> dict[str, Any]:
        chat = db.get_chat(chat_id)
        if chat is None:
            raise HTTPException(404, "Chat não encontrado.")
        return chat

    @app.post("/api/chats", status_code=201)
    async def create_chat(body: NewChat) -> dict[str, Any]:
        return db.create_chat(body.title)

    @app.get("/api/chats")
    async def list_chats() -> list[dict[str, Any]]:
        return db.list_chats()

    @app.get("/api/chats/{chat_id}")
    async def get_chat(chat_id: ChatId) -> dict[str, Any]:
        return {**require_chat(chat_id), "messages": db.list_messages(chat_id)}

    @app.delete("/api/chats/{chat_id}", status_code=204)
    async def delete_chat(chat_id: ChatId) -> None:
        if not db.delete_chat(chat_id):
            raise HTTPException(404, "Chat não encontrado.")
        active.pop(chat_id, None)  # interrompe a geração em andamento

    @app.post("/api/chats/{chat_id}/messages")
    async def send_message(chat_id: ChatId, body: NewMessage) -> StreamingResponse:
        # Sem await daqui até ocupar o chat: verificar e ocupar é atômico.
        require_chat(chat_id)
        if chat_id in active:
            raise HTTPException(409, "Este chat ainda está gerando uma resposta.")
        db.add_message(chat_id, "user", body.content)
        history = [
            {"role": message["role"], "content": message["content"]}
            for message in db.list_messages(chat_id)
        ]
        token = active[chat_id] = object()

        def release() -> None:
            if active.get(chat_id) is token:
                del active[chat_id]

        return EventStream(reply_events(chat_id, history, token, release), release)

    async def reply_events(
        chat_id: int, history: list[dict[str, str]], token: object, release: Callable[[], None]
    ) -> AsyncGenerator[str]:
        parts: list[str] = []
        final: dict[str, Any]
        try:
            async with aclosing(stream_reply(client, config, history)) as deltas:
                async for delta in deltas:
                    if active.get(chat_id) is not token:
                        break
                    parts.append(delta)
                    yield _sse({"delta": delta})
            if active.get(chat_id) is not token:
                raise LLMError("O chat foi apagado.")
            # Junta pares substitutos (emojis) que tenham chegado em trechos separados.
            reply = "".join(parts).encode("utf-16", "surrogatepass").decode("utf-16", "replace")
            if not reply:
                raise LLMError("O modelo não devolveu nenhum texto.")
            final = {"done": True, "message_id": db.add_message(chat_id, "assistant", reply)}
        except LLMError as exc:
            final = {"error": str(exc)}
        except httpx.HTTPError as exc:
            logger.warning("Falha ao falar com o LLM: %s", type(exc).__name__)
            final = {"error": "Falha na conexão com o modelo."}
        except Exception as exc:
            # Só o tipo: a mensagem poderia conter o cabeçalho com a chave.
            logger.error("Erro inesperado ao gerar resposta: %s", type(exc).__name__)
            final = {"error": "Erro interno ao gerar a resposta."}
        # Libera antes do evento final: ao recebê-lo, o cliente já pode enviar outra mensagem.
        release()
        yield _sse(final)

    @app.get("/", include_in_schema=False)
    async def index() -> FileResponse:
        return FileResponse(
            STATIC / "index.html",
            headers={"Content-Security-Policy": CSP, "Cache-Control": "no-cache"},
        )

    app.mount("/static", StaticFiles(directory=STATIC), name="static")
    return app
