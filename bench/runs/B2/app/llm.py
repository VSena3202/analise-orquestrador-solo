"""Cliente de streaming para uma API compatível com /chat/completions."""

import asyncio
import json
from collections.abc import AsyncGenerator, AsyncIterator, Sequence
from typing import Any

import httpx

TIMEOUT = httpx.Timeout(30.0, connect=10.0, read=120.0)


class LLMError(Exception):
    """Falha do LLM; a mensagem é segura para exibir ao usuário."""


async def _lines(response: httpx.Response) -> AsyncIterator[bytes]:
    # aiter_lines também quebraria em U+2028/U+0085, que podem vir crus dentro do JSON.
    buffer = bytearray()
    async for chunk in response.aiter_bytes():
        buffer += chunk
        if b"\n" in chunk:
            *lines, rest = buffer.split(b"\n")
            buffer = bytearray(rest)
            for line in lines:
                yield bytes(line).rstrip(b"\r")
    if buffer:
        yield bytes(buffer).rstrip(b"\r")


async def _deltas(response: httpx.Response) -> AsyncIterator[str]:
    async for line in _lines(response):
        if not line.startswith(b"data:"):
            continue
        payload = line[5:].decode("utf-8").strip()
        if payload == "[DONE]":
            return
        if not payload:
            continue
        event: Any = json.loads(payload)
        if event.get("error") is not None:
            raise LLMError("O modelo retornou um erro durante a resposta.")
        choices = event.get("choices")
        if not choices:
            continue
        content = (choices[0].get("delta") or {}).get("content")
        if content is not None:
            if not isinstance(content, str):
                raise LLMError("O modelo enviou uma resposta inválida.")
            if content:
                yield content
        if choices[0].get("finish_reason"):
            return
    raise LLMError("A conexão com o modelo caiu antes do fim da resposta.")


async def stream_completion(
    client: httpx.AsyncClient,
    *,
    base_url: str,
    api_key: str,
    model: str,
    messages: list[dict[str, str]],
    backoff: Sequence[float],
) -> AsyncGenerator[str]:
    """Gera os trechos de content. Repete em 429/5xx, uma vez por item de backoff."""
    url = f"{base_url.rstrip('/')}/chat/completions"
    headers = {"Authorization": f"Bearer {api_key}"}
    body = {"model": model, "messages": messages, "stream": True}
    for delay in (*backoff, None):
        async with client.stream("POST", url, headers=headers, json=body) as response:
            status = response.status_code
            if status == 200:
                async for delta in _deltas(response):
                    yield delta
                return
        if delay is None or not (status == 429 or status >= 500):
            raise LLMError(f"O modelo recusou a solicitação (HTTP {status}).")
        await asyncio.sleep(delay)
