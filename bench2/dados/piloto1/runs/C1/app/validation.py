"""Validação estrita dos valores recebidos."""

import json
import re
from typing import Any

from app.errors import invalid
from app.timeutil import parse_minutes

MAX_INT = 2**63 - 1  # maior inteiro que o SQLite guarda


def _reject_constant(_: str) -> Any:
    raise ValueError("NaN e Infinity não são JSON")


def parse_json(raw: bytes) -> Any:
    try:
        return json.loads(raw.decode("utf-8-sig"), parse_constant=_reject_constant)
    except (ValueError, RecursionError):
        raise invalid() from None


def as_object(value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise invalid()
    return value


def as_list(value: Any, *, allow_empty: bool = False) -> list[Any]:
    if not isinstance(value, list) or not (value or allow_empty):
        raise invalid()
    return value


def as_int(value: Any, low: int = 1, high: int = MAX_INT) -> int:
    if type(value) is not int or not low <= value <= high:
        raise invalid()
    return value


def as_text(value: Any) -> str:
    if not isinstance(value, str):
        raise invalid()
    text = value.strip()
    try:
        text.encode("utf-8")
    except UnicodeEncodeError:  # surrogate isolado
        raise invalid() from None
    if not text:
        raise invalid()
    return text


def as_choice(value: Any, choices: tuple[str, ...]) -> str:
    if not isinstance(value, str) or value not in choices:
        raise invalid()
    return value


def as_datetime(value: Any) -> str:
    """Confere o formato YYYY-MM-DDTHH:MM; a ordem do texto é a ordem do tempo."""
    if not isinstance(value, str) or parse_minutes(value) is None:
        raise invalid()
    return value


def query_int(value: str | None, low: int = 1) -> int:
    if value is None or not re.fullmatch(r"-?[0-9]{1,19}", value):
        raise invalid()
    return as_int(int(value), low)
