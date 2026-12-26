"""Erros de negócio da API."""

from typing import Any


class ApiError(Exception):
    """Erro devolvido ao cliente como {"error": code, **extra}."""

    def __init__(self, status: int, code: str, extra: dict[str, Any] | None = None) -> None:
        super().__init__(status, code)
        self.status = status
        self.code = code
        self.extra = extra

    @property
    def body(self) -> dict[str, Any]:
        return {"error": self.code, **(self.extra or {})}


def not_found() -> ApiError:
    return ApiError(404, "NOT_FOUND")


def invalid() -> ApiError:
    return ApiError(422, "INVALID")


def conflict(code: str) -> ApiError:
    return ApiError(409, code)
