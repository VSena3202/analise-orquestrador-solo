"""Geração em task própria, ligada ao cliente por uma fila."""

import asyncio
import json
import logging
from contextlib import aclosing
from typing import Any

import httpx
from fastapi.responses import StreamingResponse
from starlette.types import Receive, Scope, Send

from .db import Database
from .llm import LLMConfig, stream_reply

logger = logging.getLogger("app")
ERROR_EVENT = {"error": "Não foi possível gerar a resposta. Tente novamente."}


class Generation:
    """Reserva de um chat e, depois de iniciada, a task que gera a resposta."""

    def __init__(self, active: dict[int, "Generation"], chat_id: int) -> None:
        self.active = active
        self.chat_id = chat_id
        self.deleted = False
        self.task: asyncio.Task[None] | None = None
        self.queue: asyncio.Queue[dict[str, Any] | None] = asyncio.Queue()
        active[chat_id] = self

    def release(self) -> None:
        if self.active.get(self.chat_id) is self:
            del self.active[self.chat_id]

    def cancel(self) -> None:
        self.release()
        if self.task is not None:
            self.task.cancel()

    def start(
        self,
        db: Database,
        client: httpx.AsyncClient,
        config: LLMConfig,
        history: list[dict[str, str]],
    ) -> None:
        self.task = asyncio.create_task(self._run(db, client, config, history))
        # O callback roda mesmo que a task seja cancelada antes de começar.
        self.task.add_done_callback(self._finished)
        if self.deleted:
            self.task.cancel()

    def _finished(self, _: "asyncio.Task[None]") -> None:
        self.release()
        self.queue.put_nowait(None)

    def _end(self, event: dict[str, Any]) -> None:
        self.release()  # antes de o cliente receber o evento final
        self.queue.put_nowait(event)

    async def _run(
        self,
        db: Database,
        client: httpx.AsyncClient,
        config: LLMConfig,
        history: list[dict[str, str]],
    ) -> None:
        try:
            parts: list[str] = []
            async with aclosing(stream_reply(client, config, history)) as deltas:
                async for delta in deltas:
                    parts.append(delta)
                    self.queue.put_nowait({"delta": delta})
            message_id = await db.run(db.add_message, self.chat_id, "assistant", "".join(parts))
            done = {"done": True, "message_id": message_id}
            self._end(ERROR_EVENT if message_id is None else done)
        except Exception as exc:
            # Só o tipo: a mensagem de algumas exceções inclui o cabeçalho com a chave.
            logger.warning("Falha na geração do chat %s: %s", self.chat_id, type(exc).__name__)
            self._end(ERROR_EVENT)


class SSEResponse(StreamingResponse):
    """Transmite a fila e cancela a geração se o cliente desconectar."""

    def __init__(self, generation: Generation) -> None:
        super().__init__(
            iter(()),
            media_type="text/event-stream",
            headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
        )
        self.generation = generation

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        async def forward() -> None:
            await send({"type": "http.response.start", "status": 200, "headers": self.raw_headers})
            terminated = False
            while (event := await self.generation.queue.get()) is not None:
                terminated = "delta" not in event
                await send(_frame(event))
            if not terminated:  # task cancelada (chat apagado)
                await send(_frame(ERROR_EVENT))
            await send({"type": "http.response.body", "body": b"", "more_body": False})

        async def watch() -> None:
            while (await receive())["type"] != "http.disconnect":
                pass

        tasks = [asyncio.create_task(forward()), asyncio.create_task(watch())]
        try:
            done, _ = await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
            for task in done:
                task.result()
        finally:
            self.generation.cancel()
            for task in tasks:
                task.cancel()


def _frame(event: dict[str, Any]) -> dict[str, Any]:
    data = json.dumps(event, ensure_ascii=False)
    return {"type": "http.response.body", "body": f"data: {data}\n\n".encode(), "more_body": True}
