"""Cliente de streaming para uma API compatível com /chat/completions."""

import asyncio
import json
from collections.abc import AsyncGenerator, AsyncIterator, Sequence
from dataclasses import dataclass, field

import httpx

TIMEOUT = httpx.Timeout(60.0, connect=10.0)


class LLMError(Exception):
    """Falha definitiva. A mensagem nunca contém a chave nem dados da resposta."""


@dataclass(frozen=True)
class LLMConfig:
    base_url: str
    api_key: str = field(repr=False)
    model: str
    retry_delays: Sequence[float] = (0.3, 0.6)


async def stream_reply(
    client: httpx.AsyncClient, config: LLMConfig, messages: list[dict[str, str]]
) -> AsyncGenerator[str, None]:
    """Emite os trechos da resposta. Só repete em 429/5xx, antes de qualquer trecho."""
    delays = iter(config.retry_delays)
    while True:
        async with client.stream(
            "POST",
            f"{config.base_url.rstrip('/')}/chat/completions",
            headers={"Authorization": f"Bearer {config.api_key}"},
            json={"model": config.model, "messages": messages, "stream": True},
        ) as response:
            if response.is_success:
                async for delta in _parse(response):
                    yield delta
                return
            status = response.status_code
        delay = next(delays, None) if status == 429 or status >= 500 else None
        if delay is None:
            raise LLMError(f"HTTP {status}")
        await asyncio.sleep(delay)


async def _lines(response: httpx.Response) -> AsyncIterator[str]:
    # Só "\n" separa linhas: aiter_lines também quebraria em U+2028 e U+0085.
    buffer = bytearray()
    async for chunk in response.aiter_bytes():
        buffer += chunk
        if b"\n" not in chunk:
            continue
        *complete, rest = buffer.split(b"\n")
        buffer = bytearray(rest)
        for line in complete:
            yield line.removesuffix(b"\r").decode()
    if buffer:
        yield buffer.removesuffix(b"\r").decode()


async def _parse(response: httpx.Response) -> AsyncIterator[str]:
    finished = emitted = False
    try:
        async for line in _lines(response):
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                finished = True
                break
            event = json.loads(data)
            if event.get("error") is not None:
                raise LLMError("erro no stream")
            if not event.get("choices"):
                continue
            choice = event["choices"][0]
            content = (choice.get("delta") or {}).get("content")
            if isinstance(content, str) and content:
                emitted = True
                # Surrogates isolados não podem ser salvos nem reenviados.
                yield content.encode(errors="replace").decode()
            reason = choice.get("finish_reason")
            if reason == "insufficient_system_resource":
                raise LLMError(reason)
            finished = finished or bool(reason)
    except httpx.HTTPError:
        if not finished:
            raise
    if not finished:
        raise LLMError("stream incompleto")
    if not emitted:
        raise LLMError("resposta vazia")
