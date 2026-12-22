import asyncio
import json
from collections.abc import AsyncGenerator
from typing import Any

import httpx

from app.config import Settings

MAX_RETRIES = 2


class LLMError(Exception):
    """Falha definitiva; a mensagem pode ser mostrada ao usuário."""


async def _sse_data(response: httpx.Response) -> AsyncGenerator[str]:
    # Não usa aiter_lines(): ele também quebra em U+2028 e similares, que são
    # válidos dentro de uma string JSON.
    buffer = b""
    async for block in response.aiter_bytes():
        buffer += block
        *lines, buffer = buffer.split(b"\n")
        for line in lines:
            if line.startswith(b"data:"):
                yield line[5:].strip().decode()
    if buffer.startswith(b"data:"):
        yield buffer[5:].strip().decode()


async def _deltas(response: httpx.Response) -> AsyncGenerator[str]:
    finished = False
    async for data in _sse_data(response):
        if data == "[DONE]":
            return
        event = json.loads(data)
        if event.get("error"):
            raise LLMError("O LLM interrompeu a resposta com um erro.")
        for choice in (event.get("choices") or [])[:1]:
            content = (choice.get("delta") or {}).get("content")
            if content:
                yield content
            reason = choice.get("finish_reason")
            if reason == "insufficient_system_resource":  # interrupção no DeepSeek
                raise LLMError("O LLM interrompeu a resposta por falta de recursos.")
            finished = finished or bool(reason)
    if not finished:
        raise LLMError("A conexão com o LLM caiu no meio da resposta.")


async def stream_reply(
    client: httpx.AsyncClient, settings: Settings, messages: list[dict[str, Any]]
) -> AsyncGenerator[str]:
    """Emite os trechos da resposta; levanta LLMError se ela não terminar."""
    headers = {"Accept": "text/event-stream"}
    if settings.llm_api_key:
        headers["Authorization"] = f"Bearer {settings.llm_api_key}"
    url = settings.llm_base_url.rstrip("/") + "/chat/completions"
    body = {"model": settings.llm_model, "messages": messages, "stream": True}

    try:
        for attempt in range(MAX_RETRIES + 1):
            async with client.stream("POST", url, headers=headers, json=body) as response:
                status = response.status_code
                if status == 200:
                    async for delta in _deltas(response):
                        yield delta
                    return
            if status != 429 and status < 500:
                break
            if attempt < MAX_RETRIES:
                await asyncio.sleep(settings.retry_delay * 2**attempt)
        raise LLMError(f"O LLM recusou a requisição (HTTP {status}).")
    except httpx.TimeoutException as exc:
        raise LLMError("O LLM demorou demais para responder.") from exc
    except httpx.HTTPError as exc:
        raise LLMError("Falha de conexão com o LLM.") from exc
    except (ValueError, AttributeError, TypeError) as exc:
        raise LLMError("O LLM enviou uma resposta inválida.") from exc
