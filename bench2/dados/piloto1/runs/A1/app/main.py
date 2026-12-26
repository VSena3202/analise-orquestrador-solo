"""Montagem da aplicação."""

import os
from collections.abc import AsyncIterator
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException

# Importar os módulos registra as rotas.
from . import costs, machines, orders, products, quality, reports, schedule, shopfloor, stock
from .core import Executor, install_routes
from .db import init_db

MODULES = (products, stock, machines, orders, shopfloor, schedule, quality, costs, reports)


async def http_error(request: Request, error: Exception) -> JSONResponse:
    assert isinstance(error, HTTPException)
    codes = {404: "NOT_FOUND", 405: "METHOD_NOT_ALLOWED"}
    code = codes.get(error.status_code, "INVALID")
    return JSONResponse({"error": code}, error.status_code, error.headers)


async def internal_error(request: Request, error: Exception) -> JSONResponse:
    return JSONResponse({"error": "INTERNAL"}, 500)


def create_app(db_path: str | None = None) -> FastAPI:
    path = db_path or os.environ.get("DB_PATH") or "data/production.db"
    init_db(path)
    executor = Executor(path)

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        yield
        executor.close()

    app = FastAPI(title="Gestão de produção", redirect_slashes=False, lifespan=lifespan)
    app.add_exception_handler(HTTPException, http_error)
    app.add_exception_handler(Exception, internal_error)
    install_routes(app, executor)
    return app
