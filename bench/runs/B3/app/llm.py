"""Cliente do endpoint /chat/completions em streaming."""

import asyncio
import json
from collections.abc import AsyncIterator

import httpx

from app.config import Settings


class LLMError(Exception):
    """Falha definitiva. A mensagem vai ao usuário: nunca incluir dados do provedor ou a chave."""


def build_client(settings: Settings) -> httpx.AsyncClient:
    return httpx.AsyncClient(
        timeout=httpx.Timeout(settings.read_timeout, connect=settings.connect_timeout, pool=None),
        # Sem teto de conexões: um chat nunca espera por outro.
        limits=httpx.Limits(max_connections=None, max_keepalive_connections=20),
    )


async def stream_reply(
    client: httpx.AsyncClient, settings: Settings, messages: list[dict[str, str]]
) -> AsyncIterator[str]:
    url = settings.llm_base_url.rstrip("/") + "/chat/completions"
    headers = {}
    if settings.llm_api_key:
        headers["Authorization"] = f"Bearer {settings.llm_api_key}"
    body = {"model": settings.llm_model, "messages": messages, "stream": True}

    for delay in (*settings.retry_backoffs, None):
        try:
            async with client.stream("POST", url, json=body, headers=headers) as response:
                status = response.status_code
                if status == 200:
                    async for delta in _deltas(response):
                        yield delta
                    return
                if delay is None or not (status == 429 or status >= 500):
                    raise LLMError(f"O provedor do modelo respondeu HTTP {status}.")
        except (httpx.HTTPError, httpx.InvalidURL):
            raise LLMError("Falha de comunicação com o provedor do modelo.") from None
        await asyncio.sleep(delay)


async def _lines(response: httpx.Response) -> AsyncIterator[bytes]:
    # aiter_lines também quebraria em U+2028/U+0085, válidos dentro de strings JSON.
    buffer = bytearray()
    async for chunk in response.aiter_bytes():
        buffer += chunk
        *complete, rest = buffer.split(b"\n")
        buffer = rest
        for line in complete:
            yield bytes(line).removesuffix(b"\r")
    if buffer:
        yield bytes(buffer).removesuffix(b"\r")


async def _deltas(response: httpx.Response) -> AsyncIterator[str]:
    """Trechos de content; retorna só em caso de fim legítimo com alguma resposta."""
    got_content = False
    finished = False
    async for line in _lines(response):
        if not line.startswith(b"data:"):
            continue  # linhas vazias, comentários e keep-alive
        data = line[len(b"data:") :].strip()
        if data == b"[DONE]":
            finished = True
            break
        try:
            event = json.loads(data.decode("utf-8"))
            if event.get("error") is not None:
                raise LLMError("O provedor do modelo informou um erro.")
            if not event.get("choices"):
                continue  # ex.: chunk de usage
            choice = event["choices"][0]
            content = (choice.get("delta") or {}).get("content")
            reason = choice.get("finish_reason")
        except (ValueError, AttributeError, TypeError, KeyError):
            raise LLMError("Resposta inválida do provedor do modelo.") from None
        if reason == "insufficient_system_resource":
            raise LLMError("O provedor do modelo está sem recursos.")
        if isinstance(content, str) and content:
            got_content = True
            yield content
        if reason:
            finished = True
            break
    if not finished:
        raise LLMError("A resposta do modelo foi interrompida.")
    if not got_content:
        raise LLMError("O modelo não retornou conteúdo.")
