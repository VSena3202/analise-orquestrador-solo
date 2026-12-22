import asyncio
import json
from collections.abc import AsyncGenerator
from typing import Any

import httpx

from app.config import Settings

MAX_RETRIES = 2
# O provedor encerrou a geração sem concluir a resposta.
ABORTED = {"content_filter", "insufficient_system_resource"}


class LLMError(Exception):
    """Falha definitiva; a mensagem pode ser mostrada ao usuário."""


async def stream_reply(
    client: httpx.AsyncClient, settings: Settings, messages: list[dict[str, str]]
) -> AsyncGenerator[str]:
    """Produz os trechos de `content`. Só termina sem erro se a resposta foi concluída."""
    url = settings.llm_base_url.rstrip("/") + "/chat/completions"
    headers = {"Authorization": f"Bearer {settings.llm_api_key}"}
    body = {"model": settings.llm_model, "messages": messages, "stream": True}

    for attempt in range(MAX_RETRIES + 1):
        async with client.stream("POST", url, json=body, headers=headers) as response:
            status = response.status_code
            if status == 200:
                async for delta in _parse(response):
                    yield delta
                return
        if status != 429 and status < 500:
            break
        if attempt < MAX_RETRIES:
            await asyncio.sleep(settings.retry_delay * 2**attempt)
    raise LLMError(f"O modelo recusou o pedido (HTTP {status}).")


async def _parse(response: httpx.Response) -> AsyncGenerator[str]:
    finished = False
    try:
        async for line in _lines(response):
            if not line.startswith(b"data:"):
                continue  # comentários de keep-alive e linhas em branco
            data = line[5:].strip()
            if data == b"[DONE]":
                return
            delta, finish_reason = _read_event(data)
            if delta:
                yield delta
            if finish_reason in ABORTED:
                raise LLMError("O modelo interrompeu a resposta.")
            finished = finished or finish_reason is not None
    except httpx.HTTPError:
        if not finished:
            raise
    if not finished:
        raise LLMError("A conexão com o modelo caiu antes do fim da resposta.")


def _read_event(data: bytes) -> tuple[str, str | None]:
    try:
        event: Any = json.loads(data)
        if event.get("error"):
            raise LLMError("O modelo informou um erro durante a resposta.")
        choices = event.get("choices")
        if not choices:
            return "", None  # por exemplo, o evento final de "usage"
        delta = (choices[0].get("delta") or {}).get("content") or ""
        if not isinstance(delta, str):
            raise TypeError
        return delta, choices[0].get("finish_reason")
    except (ValueError, AttributeError, TypeError, LookupError) as exc:
        raise LLMError("O modelo enviou uma resposta inválida.") from exc


async def _lines(response: httpx.Response) -> AsyncGenerator[bytes]:
    # Não usa aiter_lines(): ela também quebra em U+2028 e afins, válidos dentro do JSON.
    buffer = b""
    async for chunk in response.aiter_bytes():
        *lines, buffer = (buffer + chunk).split(b"\n")
        for line in lines:
            yield line
    if buffer:
        yield buffer
