"""Aplicação FastAPI."""

import os
from collections.abc import AsyncIterator, Awaitable, Callable
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request, Response
from fastapi.concurrency import run_in_threadpool
from starlette.exceptions import HTTPException

from app import metrics, orders, products, quality, reports, scheduling, sessions, stock
from app.db import connect
from app.errors import ApiError
from app.http import Executor, Route, error_response

MODULES = (products, stock, orders, sessions, scheduling, quality, metrics, reports)


def _endpoint(route: Route) -> Callable[[Request], Awaitable[Response]]:
    async def endpoint(request: Request) -> Response:
        executor: Executor = request.app.state.executor
        return await run_in_threadpool(
            executor.run,
            route,
            request.url.path,
            request.path_params,
            request.query_params,
            await request.body(),
            request.headers.get("Idempotency-Key"),
        )

    return endpoint


async def _http_error(_: Request, error: Exception) -> Response:
    status = error.status_code if isinstance(error, HTTPException) else 500
    codes = {404: "NOT_FOUND", 405: "METHOD_NOT_ALLOWED"}
    return error_response(ApiError(status, codes.get(status, "INTERNAL_ERROR")))


def create_app(db_path: str | None = None) -> FastAPI:
    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        app.state.executor = Executor(
            connect(db_path or os.environ.get("DB_PATH") or "data/producao.db")
        )
        yield
        app.state.executor.close()

    app = FastAPI(title="Gestão de produção", lifespan=lifespan, redirect_slashes=False)
    for module in MODULES:
        for route in module.router.routes:
            app.add_api_route(
                route.path,
                _endpoint(route),
                methods=[route.method],
                status_code=route.status,
                name=route.handler.__name__,
                description=route.handler.__doc__,
                response_model=None,
            )
    app.add_exception_handler(HTTPException, _http_error)
    app.add_exception_handler(Exception, _http_error)
    return app


app = create_app()
