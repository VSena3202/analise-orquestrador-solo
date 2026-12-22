import asyncio
import json
import logging
from collections.abc import AsyncGenerator
from contextlib import aclosing
from typing import Any

import httpx

from .config import Settings

logger = logging.getLogger(__name__)

# Motivos de término que significam resposta interrompida, não concluída.
FAILED_FINISH = {"content_filter", "insufficient_system_resource"}


class LLMError(Exception):
    """Falha definitiva; a mensagem pode ser exibida ao usuário."""


async def stream_completion(
    client: httpx.AsyncClient, settings: Settings, messages: list[dict[str, str]]
) -> AsyncGenerator[str]:
    """Produz os trechos de `content`. Só termina normalmente se a resposta veio completa."""
    url = settings.llm_base_url.rstrip("/") + "/chat/completions"
    headers = {"Accept": "text/event-stream"}
    if settings.llm_api_key:
        headers["Authorization"] = f"Bearer {settings.llm_api_key}"
    payload = {"model": settings.llm_model, "messages": messages, "stream": True}

    try:
        for delay in (*settings.retry_delays, None):
            async with client.stream("POST", url, headers=headers, json=payload) as response:
                status = response.status_code
                if status == 200:
                    async with aclosing(_parse_stream(response)) as deltas:
                        async for delta in deltas:
                            yield delta
                    return
            logger.warning("LLM respondeu HTTP %s", status)
            if delay is None or not (status == 429 or status >= 500):
                raise LLMError(f"O modelo respondeu com erro (HTTP {status}).")
            await asyncio.sleep(delay)
    except httpx.TimeoutException as exc:
        raise LLMError("O modelo demorou demais para responder.") from exc
    except (httpx.HTTPError, httpx.InvalidURL) as exc:
        logger.warning("Falha de conexão com o LLM: %s", type(exc).__name__)
        raise LLMError("Falha na conexão com o modelo.") from exc


async def _sse_data(response: httpx.Response) -> AsyncGenerator[bytes]:
    # aiter_lines() também quebraria em U+2028 e afins, válidos dentro do JSON.
    buffer = b""
    async for chunk in response.aiter_bytes():
        *lines, buffer = (buffer + chunk).split(b"\n")
        for line in lines:
            if line.startswith(b"data:"):
                yield line[5:].strip()
    if buffer.startswith(b"data:"):
        yield buffer[5:].strip()


async def _parse_stream(response: httpx.Response) -> AsyncGenerator[str]:
    finished = False
    async with aclosing(_sse_data(response)) as events:
        async for data in events:
            if data == b"[DONE]":
                return
            if not data:
                continue
            content, finish_reason = _parse_chunk(data)
            if content:
                yield content
            if finish_reason in FAILED_FINISH:
                raise LLMError("O modelo interrompeu a resposta.")
            finished = finished or finish_reason is not None
    if not finished:
        raise LLMError("A conexão com o modelo caiu no meio da resposta.")


def _parse_chunk(data: bytes) -> tuple[str | None, str | None]:
    try:
        chunk: Any = json.loads(data)
        if chunk.get("error"):
            raise LLMError("O modelo informou um erro durante a resposta.")
        if not chunk.get("choices"):
            return None, None  # ex.: trecho só com "usage"
        choice = chunk["choices"][0]
        content = (choice.get("delta") or {}).get("content")
        if content is not None and not isinstance(content, str):
            raise TypeError("content não é texto")
        return content, choice.get("finish_reason")
    except (ValueError, TypeError, AttributeError, LookupError) as exc:
        raise LLMError("O modelo enviou uma resposta inválida.") from exc
