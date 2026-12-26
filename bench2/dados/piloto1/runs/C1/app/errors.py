"""Erros de negócio, sempre no formato {"error": "CODIGO"}."""

from typing import Any


class ApiError(Exception):
    def __init__(self, status: int, code: str, **extra: Any) -> None:
        super().__init__(code)
        self.status = status
        self.body: dict[str, Any] = {"error": code, **extra}


def not_found() -> ApiError:
    return ApiError(404, "NOT_FOUND")


def invalid() -> ApiError:
    return ApiError(422, "INVALID")


def conflict(code: str) -> ApiError:
    return ApiError(409, code)
