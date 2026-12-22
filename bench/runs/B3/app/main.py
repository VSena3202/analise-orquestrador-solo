import asyncio
import json
import logging
import mimetypes
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
from pathlib import Path
from typing import Annotated, Any

from fastapi import FastAPI, HTTPException, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import FileResponse, JSONResponse, Response, StreamingResponse
from fastapi.staticfiles import StaticFiles
from pydantic import AfterValidator, BaseModel, Field
from starlette.types import Receive, Scope, Send

from app.config import Settings
from app.db import Database
from app.llm import LLMError, build_client, stream_reply

logger = logging.getLogger(__name__)

STATIC_DIR = Path(__file__).parent / "static"
PAGE_HEADERS = {
    "Content-Security-Policy": "default-src 'self'; base-uri 'none'; frame-ancestors 'none'",
    "X-Content-Type-Options": "nosniff",
}
# O registro do Windows pode associar .js a outro tipo.
mimetypes.add_type("text/javascript", ".js")


def _valid_text(value: str) -> str:
    if not value.strip():
        raise ValueError("não pode ser vazio")
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        raise ValueError("contém caracteres inválidos") from None
    return value


Text = Annotated[str, AfterValidator(_valid_text)]


class NewChat(BaseModel):
    title: Text


class NewMessage(BaseModel):
    content: Annotated[Text, Field(max_length=4000)]


class Generation:
    """Lock de um chat: pertence a este objeto enquanto a resposta é gerada."""

    def __init__(self, active: dict[int, "Generation"], chat_id: int) -> None:
        self.active = active
        self.chat_id = chat_id
        self.task: asyncio.Task[None] | None = None
        self.deleted = False
        active[chat_id] = self

    def release(self) -> None:
        if self.active.get(self.chat_id) is self:
            del self.active[self.chat_id]

    def cancel(self) -> None:
        if self.task is not None:
            self.task.cancel()
        self.release()

    def delete(self) -> None:
        self.deleted = True
        self.cancel()


class GenerationResponse(StreamingResponse):
    """SSE que cancela a geração e libera o lock em qualquer desfecho.

    Vale mesmo que o corpo nunca chegue a ser iterado, e detecta a desconexão
    do cliente enquanto o LLM está em silêncio, em qualquer versão do ASGI.
    """

    def __init__(self, generation: Generation, events: AsyncIterator[str]) -> None:
        super().__init__(
            events,
            media_type="text/event-stream",
            headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
        )
        self.generation = generation

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        sender = asyncio.ensure_future(self.stream_response(send))
        watcher = asyncio.ensure_future(self.listen_for_disconnect(receive))
        try:
            await asyncio.wait({sender, watcher}, return_when=asyncio.FIRST_COMPLETED)
        finally:
            self.generation.cancel()
            sender.cancel()
            watcher.cancel()
            results = await asyncio.gather(sender, watcher, return_exceptions=True)
        for result in results:
            if isinstance(result, Exception) and not isinstance(result, OSError):
                raise result


def _sse(payload: dict[str, object]) -> str:
    return f"data: {json.dumps(payload)}\n\n"


async def _generate(
    app: FastAPI,
    generation: Generation,
    history: list[dict[str, str]],
    queue: asyncio.Queue[str | None],
) -> None:
    db: Database = app.state.db
    final: dict[str, object]
    try:
        parts: list[str] = []
        async for delta in stream_reply(app.state.client, app.state.settings, history):
            parts.append(delta)
            queue.put_nowait(_sse({"delta": delta}))
        # Reúne pares surrogate divididos entre trechos; isolados viram U+FFFD.
        reply = "".join(parts).encode("utf-16", "surrogatepass").decode("utf-16", "replace")
        message_id = await db.run(db.add_message, generation.chat_id, "assistant", reply)
        if message_id is None:
            raise LLMError("O chat foi apagado.")
        final = {"done": True, "message_id": message_id}
    except LLMError as error:
        final = {"error": str(error)}
    except Exception as error:
        # Só o tipo: a mensagem ou o traceback poderiam conter a chave.
        logger.error("Falha ao gerar resposta: %s", type(error).__name__)
        final = {"error": "Erro interno ao gerar a resposta."}
    generation.release()  # antes de o cliente ler done/error
    queue.put_nowait(_sse(final))


async def _events(
    app: FastAPI, generation: Generation, history: list[dict[str, str]]
) -> AsyncIterator[str]:
    queue: asyncio.Queue[str | None] = asyncio.Queue()
    if not generation.deleted:
        generation.task = asyncio.create_task(_generate(app, generation, history, queue))
        generation.task.add_done_callback(lambda _: queue.put_nowait(None))
        while (event := await queue.get()) is not None:
            yield event
        if not generation.task.cancelled():
            return
    generation.release()
    yield _sse({"error": "A geração foi interrompida."})


def _check_id(chat_id: int) -> None:
    if not -(2**63) <= chat_id < 2**63:
        raise _not_found()


def _not_found() -> HTTPException:
    return HTTPException(404, "Chat não encontrado.")


def create_app(settings: Settings) -> FastAPI:
    active: dict[int, Generation] = {}

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        app.state.db = Database(settings.db_path)
        try:
            async with build_client(settings) as client:
                app.state.client = client
                yield
        finally:
            app.state.db.close()

    app = FastAPI(lifespan=lifespan)
    app.state.settings = settings
    app.state.active = active

    @app.exception_handler(RequestValidationError)
    async def invalid_request(request: Request, error: RequestValidationError) -> JSONResponse:
        # Sem ecoar o input, que pode nem ser serializável.
        detail = [{"type": e["type"], "msg": e["msg"]} for e in error.errors()]
        return JSONResponse({"detail": detail}, status_code=422)

    @app.post("/api/chats", status_code=201)
    async def create_chat(body: NewChat) -> dict[str, Any]:
        db: Database = app.state.db
        return await db.run(db.create_chat, body.title)

    @app.get("/api/chats")
    async def list_chats() -> list[dict[str, Any]]:
        db: Database = app.state.db
        return await db.run(db.list_chats)

    @app.get("/api/chats/{chat_id}")
    async def get_chat(chat_id: int) -> dict[str, Any]:
        _check_id(chat_id)
        db: Database = app.state.db
        chat = await db.run(db.get_chat, chat_id)
        if chat is None:
            raise _not_found()
        return chat

    @app.delete("/api/chats/{chat_id}", status_code=204)
    async def delete_chat(chat_id: int) -> Response:
        _check_id(chat_id)
        db: Database = app.state.db
        if not await db.run(db.delete_chat, chat_id):
            raise _not_found()
        if chat_id in active:
            active[chat_id].delete()
        return Response(status_code=204)

    @app.post("/api/chats/{chat_id}/messages")
    async def post_message(chat_id: int, body: NewMessage) -> Response:
        _check_id(chat_id)
        db: Database = app.state.db
        if chat_id in active:
            raise HTTPException(409, "Este chat já está gerando uma resposta.")
        generation = Generation(active, chat_id)  # sem await desde a checagem: atômico
        try:
            if await db.run(db.add_message, chat_id, "user", body.content) is None:
                raise _not_found()
            history = await db.run(db.history, chat_id)
            return GenerationResponse(generation, _events(app, generation, history))
        except BaseException:
            generation.release()
            raise

    @app.get("/")
    async def index() -> Response:
        page = STATIC_DIR / "index.html"
        if not page.is_file():
            raise HTTPException(404, "Página não encontrada.")
        return FileResponse(page, headers=PAGE_HEADERS)

    app.mount("/static", StaticFiles(directory=STATIC_DIR, check_dir=False), name="static")
    return app


app = create_app(Settings.from_env())
