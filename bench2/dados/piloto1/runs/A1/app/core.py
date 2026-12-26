"""Registro de rotas e execução atômica, com idempotência."""

import hashlib
import json
import sqlite3
import threading
from collections.abc import Callable, Iterator
from contextlib import contextmanager
from dataclasses import dataclass
from typing import Any

from fastapi import FastAPI, Request, Response
from fastapi.responses import JSONResponse
from starlette.concurrency import run_in_threadpool

from .db import connect
from .errors import ApiError, conflict, invalid
from .validation import as_object, parse_json


@dataclass
class Context:
    conn: sqlite3.Connection
    path: dict[str, str]
    query: dict[str, str]
    body: bytes

    def json(self) -> dict[str, Any]:
        try:
            return as_object(parse_json(self.body))
        except ValueError:
            raise invalid() from None


Handler = Callable[[Context], Any]


@dataclass(frozen=True)
class Route:
    method: str
    path: str
    status: int
    handler: Handler


ROUTES: list[Route] = []


def get(path: str) -> Callable[[Handler], Handler]:
    return _register("GET", path, 200)


def post(path: str, status: int = 201) -> Callable[[Handler], Handler]:
    return _register("POST", path, status)


def _register(method: str, path: str, status: int) -> Callable[[Handler], Handler]:
    def decorator(handler: Handler) -> Handler:
        ROUTES.append(Route(method, path, status, handler))
        return handler

    return decorator


def body_hash(body: bytes) -> str:
    """Hash do corpo; JSON equivalente (espaços, ordem de campos) é igual."""
    try:
        canonical = json.dumps(parse_json(body), sort_keys=True).encode()
    except (ValueError, RecursionError):
        canonical = body
    return hashlib.sha256(canonical).hexdigest()


class Executor:
    """Executa cada requisição em uma transação própria.

    As escritas são serializadas: a trava evita disputa entre threads e
    BEGIN IMMEDIATE protege contra outros processos no mesmo arquivo.
    """

    def __init__(self, db_path: str) -> None:
        self._db_path = db_path
        self._write_lock = threading.Lock()
        # Conexões ociosas: fechar a última a cada requisição forçaria um
        # checkpoint do WAL. append e pop de lista são atômicos.
        self._idle: list[sqlite3.Connection] = []

    def close(self) -> None:
        while self._idle:
            self._idle.pop().close()

    @contextmanager
    def _transaction(self, begin: str) -> Iterator[sqlite3.Connection]:
        try:
            conn = self._idle.pop()
        except IndexError:
            conn = connect(self._db_path)
        try:
            conn.execute(begin)
            yield conn
            conn.execute("COMMIT")
        except BaseException:
            if conn.in_transaction:
                conn.execute("ROLLBACK")
            raise
        finally:
            self._idle.append(conn)

    def run(self, route: Route, request: Request, body: bytes) -> Response:
        try:
            if route.method == "GET":
                with self._transaction("BEGIN") as conn:
                    return self._respond(route, self._context(conn, request, body))
            with self._write_lock, self._transaction("BEGIN IMMEDIATE") as conn:
                return self._write(route, self._context(conn, request, body), request)
        except ApiError as error:
            return JSONResponse(error.body, error.status)
        except OverflowError:
            # Resultado que não cabe em um inteiro do SQLite.
            return JSONResponse(invalid().body, 422)

    @staticmethod
    def _context(conn: sqlite3.Connection, request: Request, body: bytes) -> Context:
        return Context(conn, request.path_params, dict(request.query_params), body)

    def _write(self, route: Route, context: Context, request: Request) -> Response:
        key = request.headers.get("idempotency-key")
        if not key:
            return self._respond(route, context)
        target = f"{route.method} {request.url.path}"
        saved = self._replay(context.conn, key, target, context.body)
        if saved is not None:
            return saved
        response = self._respond(route, context)
        context.conn.execute(
            "INSERT INTO idempotency VALUES (?, ?, ?, ?, ?, ?)",
            (
                key,
                target,
                body_hash(context.body),
                response.status_code,
                response.headers["content-type"],
                bytes(response.body),
            ),
        )
        return response

    @staticmethod
    def _replay(conn: sqlite3.Connection, key: str, target: str, body: bytes) -> Response | None:
        saved = conn.execute("SELECT * FROM idempotency WHERE key = ?", (key,)).fetchone()
        if saved is None:
            return None
        if saved["route"] != target or saved["body_hash"] != body_hash(body):
            raise conflict("IDEMPOTENCY_CONFLICT")
        return Response(
            saved["response"], saved["status"], headers={"content-type": saved["content_type"]}
        )

    @staticmethod
    def _respond(route: Route, context: Context) -> Response:
        result = route.handler(context)
        if isinstance(result, Response):
            return result
        return JSONResponse(result, route.status)


def install_routes(app: FastAPI, executor: Executor) -> None:
    def make_endpoint(route: Route) -> Callable[[Request], Any]:
        async def endpoint(request: Request) -> Response:
            body = await request.body()
            return await run_in_threadpool(executor.run, route, request, body)

        return endpoint

    for route in ROUTES:
        app.add_api_route(
            route.path,
            make_endpoint(route),
            methods=[route.method],
            status_code=route.status,
            name=route.handler.__name__,
            response_model=None,
        )
