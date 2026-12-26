"""Montagem da aplicação FastAPI."""

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from starlette.exceptions import HTTPException

from app import (
    costs,
    importing,
    kpis,
    machines,
    orders,
    products,
    quality,
    reports,
    schedule,
    sessions,
    stock,
)
from app.core.db import db_path_from_env, init_db
from app.core.errors import ApiError

_MODULES = (
    products,
    stock,
    importing,
    machines,
    orders,
    sessions,
    reports,
    schedule,
    quality,
    costs,
    kpis,
)
_HTTP_CODES = {404: "NOT_FOUND", 405: "METHOD_NOT_ALLOWED"}


async def _api_error(_: Request, error: Exception) -> JSONResponse:
    assert isinstance(error, ApiError)
    return JSONResponse(error.body, status_code=error.status)


async def _http_error(_: Request, error: Exception) -> JSONResponse:
    assert isinstance(error, HTTPException)
    code = _HTTP_CODES.get(error.status_code, "INVALID")
    return JSONResponse({"error": code}, status_code=error.status_code, headers=error.headers)


async def _validation_error(_: Request, __: Exception) -> JSONResponse:
    return JSONResponse({"error": "INVALID"}, status_code=422)


async def _internal_error(_: Request, __: Exception) -> JSONResponse:
    return JSONResponse({"error": "INTERNAL"}, status_code=500)


def create_app() -> FastAPI:
    db_path = db_path_from_env()
    init_db(db_path)
    application = FastAPI(title="Gestão de produção", redirect_slashes=False)
    application.state.db_path = db_path
    application.add_exception_handler(ApiError, _api_error)
    application.add_exception_handler(HTTPException, _http_error)
    application.add_exception_handler(RequestValidationError, _validation_error)
    application.add_exception_handler(Exception, _internal_error)
    for module in _MODULES:
        application.include_router(module.api.router)
    return application


app = create_app()
