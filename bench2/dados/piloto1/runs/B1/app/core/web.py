"""Roteador de handlers síncronos com transação e idempotência."""

import hashlib
import json
import math
import re
import sqlite3
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from typing import Any

from fastapi import APIRouter, Request, Response
from fastapi.concurrency import run_in_threadpool

from app.core.db import read_tx, write_tx
from app.core.errors import ApiError, conflict, invalid, not_found

Handler = Callable[["Ctx"], Any]

_DIGITS = re.compile(r"[0-9]+")
_MAX_ID = 2**63 - 1


def _reject_constant(_: str) -> Any:
    raise ValueError("constante não permitida")


def _finite_float(text: str) -> float:
    value = float(text)
    if not math.isfinite(value):
        raise ValueError("número fora do intervalo")
    return value


def _parse_json(raw: bytes) -> Any:
    """Levanta ValueError ou RecursionError se não for JSON estrito em UTF-8."""
    return json.loads(
        raw.decode("utf-8"), parse_constant=_reject_constant, parse_float=_finite_float
    )


@dataclass
class Ctx:
    conn: sqlite3.Connection
    path: dict[str, str]
    query: Mapping[str, str]
    raw: bytes

    def body(self) -> dict[str, Any]:
        try:
            value = _parse_json(self.raw)
        except (ValueError, RecursionError) as error:
            raise invalid() from error
        if not isinstance(value, dict):
            raise invalid()
        return value

    def path_id(self, name: str) -> int:
        text = self.path[name]
        if not _DIGITS.fullmatch(text):
            raise not_found()
        digits = text.lstrip("0") or "0"
        if len(digits) > len(str(_MAX_ID)) or int(digits) > _MAX_ID:
            raise not_found()
        return int(digits)


def _body_hash(raw: bytes) -> str:
    try:
        canonical = json.dumps(_parse_json(raw), sort_keys=True, separators=(",", ":"))
        data = b"json:" + canonical.encode("ascii")
    except (ValueError, RecursionError):
        data = b"raw:" + raw
    return hashlib.sha256(data).hexdigest()


def _invoke(handler: Handler, ctx: Ctx, status: int) -> Response:
    try:
        result = handler(ctx)
        if isinstance(result, Response):
            return result
        content = json.dumps(result, ensure_ascii=False, separators=(",", ":"), allow_nan=False)
    except OverflowError as error:
        raise invalid() from error
    return Response(content.encode("utf-8"), status_code=status, media_type="application/json")


class _Discard(Exception):
    """Desfaz a transação e ainda assim entrega a resposta."""

    def __init__(self, response: Response) -> None:
        super().__init__()
        self.response = response


def _probe_conflict(handler: Handler, ctx: Ctx, status: int) -> Response:
    """Chave reutilizada: 404 e 422 do handler têm precedência sobre o 409."""
    try:
        response = _invoke(handler, ctx, status)
    except ApiError as error:
        if error.status in (404, 422):
            raise
        raise conflict("IDEMPOTENCY_CONFLICT") from error
    except Exception as error:
        raise conflict("IDEMPOTENCY_CONFLICT") from error
    if response.status_code in (404, 422):
        raise _Discard(response)
    raise conflict("IDEMPOTENCY_CONFLICT")


def _run_get(db_path: str, handler: Handler, status: int, request: Request) -> Response:
    with read_tx(db_path) as conn:
        ctx = Ctx(conn, dict(request.path_params), request.query_params, b"")
        return _invoke(handler, ctx, status)


def _run_post(
    db_path: str, handler: Handler, status: int, request: Request, raw: bytes
) -> Response:
    key = request.headers.get("idempotency-key") or None
    route = (request.method, request.url.path, _body_hash(raw) if key else "")
    try:
        with write_tx(db_path) as conn:
            ctx = Ctx(conn, dict(request.path_params), request.query_params, raw)
            if key is not None:
                saved = conn.execute(
                    "SELECT * FROM idempotency WHERE key = ?", (key,)
                ).fetchone()
                if saved is not None:
                    if (saved["method"], saved["path"], saved["body_hash"]) != route:
                        return _probe_conflict(handler, ctx, status)
                    return Response(
                        saved["response"],
                        status_code=saved["status"],
                        headers={"content-type": saved["content_type"]},
                    )
            response = _invoke(handler, ctx, status)
            if not 200 <= response.status_code < 300:
                raise _Discard(response)
            if key is not None:
                conn.execute(
                    "INSERT INTO idempotency VALUES (?, ?, ?, ?, ?, ?, ?)",
                    (
                        key,
                        *route,
                        response.status_code,
                        response.headers.get("content-type", ""),
                        bytes(response.body),
                    ),
                )
            return response
    except _Discard as discarded:
        return discarded.response


class ApiRouter:
    def __init__(self) -> None:
        self.router = APIRouter()

    def get(self, path: str, status: int = 200) -> Callable[[Handler], Handler]:
        def register(handler: Handler) -> Handler:
            async def endpoint(request: Request) -> Response:
                db_path: str = request.app.state.db_path
                return await run_in_threadpool(_run_get, db_path, handler, status, request)

            self._add(path, "GET", status, handler, endpoint)
            return handler

        return register

    def post(self, path: str, status: int = 200) -> Callable[[Handler], Handler]:
        def register(handler: Handler) -> Handler:
            async def endpoint(request: Request) -> Response:
                db_path: str = request.app.state.db_path
                raw = await request.body()
                return await run_in_threadpool(
                    _run_post, db_path, handler, status, request, raw
                )

            self._add(path, "POST", status, handler, endpoint)
            return handler

        return register

    def _add(
        self,
        path: str,
        method: str,
        status: int,
        handler: Handler,
        endpoint: Callable[..., Any],
    ) -> None:
        self.router.add_api_route(
            path,
            endpoint,
            methods=[method],
            status_code=status,
            name=handler.__name__,
            response_model=None,
        )
