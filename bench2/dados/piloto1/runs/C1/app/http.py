"""Execução das rotas: uma transação por requisição, com idempotência."""

import hashlib
import json
import re
import sqlite3
import threading
from collections.abc import Callable, Mapping
from dataclasses import dataclass
from functools import cached_property
from typing import Any

from fastapi import Response

from app.errors import ApiError, conflict, not_found
from app.validation import MAX_INT, as_object, parse_json

JSON_TYPE = "application/json"


@dataclass(frozen=True)
class Req:
    db: sqlite3.Connection
    params: Mapping[str, str]
    query: Mapping[str, str]
    raw: bytes

    def path_int(self, name: str) -> int:
        """Inteiro da URL; o que não tem forma de id não existe, portanto 404."""
        text = self.params[name]
        if not re.fullmatch(r"[1-9][0-9]{0,18}", text) or int(text) > MAX_INT:
            raise not_found()
        return int(text)

    @cached_property
    def body(self) -> dict[str, Any]:
        return as_object(parse_json(self.raw))


Handler = Callable[[Req], Any]


@dataclass(frozen=True)
class Route:
    method: str
    path: str
    status: int
    handler: Handler
    raw_body: bool


class Router:
    def __init__(self) -> None:
        self.routes: list[Route] = []

    def get(self, path: str) -> Callable[[Handler], Handler]:
        return self._add("GET", path, 200)

    def post(
        self, path: str, status: int = 201, *, raw_body: bool = False
    ) -> Callable[[Handler], Handler]:
        return self._add("POST", path, status, raw_body)

    def _add(
        self, method: str, path: str, status: int, raw_body: bool = False
    ) -> Callable[[Handler], Handler]:
        def register(handler: Handler) -> Handler:
            self.routes.append(Route(method, path, status, handler, raw_body))
            return handler

        return register


def dump(value: Any) -> str:
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"))


def error_response(error: ApiError) -> Response:
    return Response(dump(error.body), error.status, media_type=JSON_TYPE)


def _fingerprint(route: Route, raw: bytes) -> str:
    """Identifica o corpo. Em JSON, espaços e ordem das chaves não importam."""
    content = raw
    if not route.raw_body:
        try:
            content = json.dumps(parse_json(raw), sort_keys=True).encode()
        except (ApiError, RecursionError):
            content = raw
    return hashlib.sha256(content).hexdigest()


class Executor:
    """Serializa as requisições sobre uma única conexão."""

    def __init__(self, db: sqlite3.Connection) -> None:
        self._db = db
        self._lock = threading.Lock()

    def close(self) -> None:
        with self._lock:
            self._db.close()

    def run(
        self,
        route: Route,
        path: str,
        params: Mapping[str, str],
        query: Mapping[str, str],
        raw: bytes,
        key: str | None,
    ) -> Response:
        req = Req(self._db, params, query, raw)
        with self._lock:
            self._db.execute("BEGIN IMMEDIATE" if route.method == "POST" else "BEGIN")
            try:
                if route.method == "POST" and key:
                    response = self._run_idempotent(route, path, req, key)
                else:
                    response = self._respond(route, req)
                self._db.execute("COMMIT")
                return response
            except ApiError as error:
                return error_response(error)
            finally:
                if self._db.in_transaction:
                    self._db.execute("ROLLBACK")

    @staticmethod
    def _respond(route: Route, req: Req) -> Response:
        result = route.handler(req)
        if isinstance(result, Response):
            return result
        return Response(dump(result), route.status, media_type=JSON_TYPE)

    def _run_idempotent(self, route: Route, path: str, req: Req, key: str) -> Response:
        fingerprint = _fingerprint(route, req.raw)
        saved = self._db.execute("SELECT * FROM idempotency WHERE key = ?", (key,)).fetchone()
        if saved is None:
            response = self._respond(route, req)
            self._db.execute(
                "INSERT INTO idempotency VALUES (?, ?, ?, ?, ?)",
                (key, path, fingerprint, response.status_code, bytes(response.body).decode()),
            )
            return response
        if (saved["path"], saved["fingerprint"]) == (path, fingerprint):
            return Response(saved["response"], saved["status"], media_type=JSON_TYPE)
        # G2: 404 e 422 vêm antes de qualquer 409. A rota é avaliada só para
        # descobrir esses erros; o conflito levantado a seguir desfaz tudo.
        try:
            route.handler(req)
        except ApiError as error:
            if error.status != 409:
                raise
        raise conflict("IDEMPOTENCY_CONFLICT")
