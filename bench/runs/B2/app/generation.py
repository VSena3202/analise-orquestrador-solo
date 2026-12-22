"""Resposta SSE que controla o ciclo de vida de uma geração."""

import asyncio
import json
import logging
from contextlib import aclosing
from typing import Any

import httpx
from starlette.responses import Response
from starlette.types import Message, Receive, Scope, Send

from app.db import Database
from app.llm import LLMError, stream_completion
from app.settings import Settings

logger = logging.getLogger("uvicorn.error")


class Generation:
    """Reserva de um chat enquanto a resposta é gerada."""

    def __init__(self) -> None:
        self.task: asyncio.Task[dict[str, object]] | None = None
        self.deleted = False

    def cancel_deleted(self) -> None:
        self.deleted = True
        if self.task is not None:
            self.task.cancel()


def _event(data: dict[str, object]) -> Message:
    # ensure_ascii (padrão) mantém o envio válido mesmo com surrogates vindos do LLM.
    body = f"data: {json.dumps(data)}\n\n".encode()
    return {"type": "http.response.body", "body": body, "more_body": True}


async def _wait_disconnect(receive: Receive) -> None:
    while (await receive())["type"] != "http.disconnect":
        pass


class GenerationResponse(Response):
    media_type = "text/event-stream"

    def __init__(
        self,
        chat_id: int,
        history: list[dict[str, str]],
        running: dict[int, Generation],
        db: Database,
        client: httpx.AsyncClient,
        settings: Settings,
    ) -> None:
        self.status_code = 200
        self.background = None
        self.init_headers({"Cache-Control": "no-cache", "X-Accel-Buffering": "no"})
        self.chat_id = chat_id
        self.history = history
        self.running = running
        self.db = db
        self.client = client
        self.settings = settings
        self.generation = running[chat_id]

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        tasks: list[asyncio.Task[Any]] = []
        try:
            await send(
                {"type": "http.response.start", "status": 200, "headers": self.raw_headers}
            )
            work = asyncio.create_task(self._generate(send))
            watcher = asyncio.create_task(_wait_disconnect(receive))
            tasks = [work, watcher]
            self.generation.task = work
            if self.generation.deleted:
                work.cancel()
            await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            if not work.done():
                return  # cliente desconectou
            if work.cancelled():
                final: dict[str, object] = {"error": "O chat foi apagado durante a geração."}
            else:
                final = work.result()
            # Liberar antes de avisar o cliente, para ele já poder mandar outra mensagem.
            self._release()
            await send({**_event(final), "more_body": False})
        finally:
            for task in tasks:
                task.cancel()
            self._release()
            await asyncio.gather(*tasks, return_exceptions=True)

    def _release(self) -> None:
        if self.running.get(self.chat_id) is self.generation:
            del self.running[self.chat_id]

    async def _generate(self, send: Send) -> dict[str, object]:
        """Repassa os trechos, salva a resposta completa e devolve o evento final."""
        parts: list[str] = []
        try:
            stream = stream_completion(
                self.client,
                base_url=self.settings.llm_base_url,
                api_key=self.settings.llm_api_key,
                model=self.settings.llm_model,
                messages=self.history,
                backoff=self.settings.backoff,
            )
            async with aclosing(stream):
                async for delta in stream:
                    parts.append(delta)
                    await send(_event({"delta": delta}))
            if not parts:
                return {"error": "O modelo não retornou nenhum conteúdo."}
            # Une pares de surrogates divididos entre trechos e substitui os isolados.
            text = "".join(parts).encode("utf-16", "surrogatepass").decode("utf-16", "replace")
            message_id = self.db.add_message(self.chat_id, "assistant", text)
            return {"done": True, "message_id": message_id}
        except LLMError as exc:
            return {"error": str(exc)}
        except Exception as exc:
            # Só o tipo: o texto da exceção pode conter cabeçalhos com a chave.
            logger.error("Falha na geração do chat %s: %s", self.chat_id, type(exc).__name__)
            return {"error": "Não foi possível obter a resposta do modelo."}
