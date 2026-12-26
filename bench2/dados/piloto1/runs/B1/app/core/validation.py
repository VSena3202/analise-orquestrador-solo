"""Validação de corpo e query; toda falha é 422 INVALID."""

import re
from collections.abc import Collection, Mapping
from datetime import datetime
from typing import Any

from app.core.errors import invalid

_MIN_INT = -(2**63)
_MAX_INT = 2**63 - 1
_DATETIME = re.compile(r"([0-9]{4})-([0-9]{2})-([0-9]{2})T([0-9]{2}):([0-9]{2})")
_TIME = re.compile(r"([01][0-9]|2[0-3]):[0-5][0-9]")
_QUERY_INT = re.compile(r"-?[0-9]+")


def get_int(
    body: Mapping[str, Any], key: str, *, minimum: int | None = None, maximum: int | None = None
) -> int:
    value = body.get(key)
    if type(value) is not int or not _MIN_INT <= value <= _MAX_INT:
        raise invalid()
    if minimum is not None and value < minimum:
        raise invalid()
    if maximum is not None and value > maximum:
        raise invalid()
    return value


def get_text(body: Mapping[str, Any], key: str) -> str:
    value = body.get(key)
    if not isinstance(value, str):
        raise invalid()
    text = value.strip()
    try:
        text.encode("utf-8")
    except UnicodeEncodeError as error:
        raise invalid() from error
    if not text:
        raise invalid()
    return text


def get_choice(body: Mapping[str, Any], key: str, options: Collection[str]) -> str:
    value = body.get(key)
    if not isinstance(value, str) or value not in options:
        raise invalid()
    return value


def get_bool(body: Mapping[str, Any], key: str, default: bool) -> bool:
    if key not in body:
        return default
    value = body[key]
    if not isinstance(value, bool):
        raise invalid()
    return value


def parse_datetime_text(value: object) -> str:
    match = _DATETIME.fullmatch(value) if isinstance(value, str) else None
    if match is None:
        raise invalid()
    year, month, day, hour, minute = (int(part) for part in match.groups())
    try:
        datetime(year, month, day, hour, minute)
    except ValueError as error:
        raise invalid() from error
    return match.group(0)


def get_datetime(body: Mapping[str, Any], key: str) -> str:
    return parse_datetime_text(body.get(key))


def get_list(body: Mapping[str, Any], key: str, *, min_items: int = 0) -> list[dict[str, Any]]:
    value = body.get(key)
    if not isinstance(value, list) or len(value) < min_items:
        raise invalid()
    if not all(isinstance(item, dict) for item in value):
        raise invalid()
    return value


def get_time(body: Mapping[str, Any], key: str) -> str:
    value = body.get(key)
    if not isinstance(value, str) or not _TIME.fullmatch(value):
        raise invalid()
    return value


def query_int(
    query: Mapping[str, str], key: str, *, minimum: int | None = None, required: bool = True
) -> int | None:
    text = query.get(key)
    if text is None:
        if required:
            raise invalid()
        return None
    if not _QUERY_INT.fullmatch(text):
        raise invalid()
    try:
        value = int(text)
    except ValueError as error:  # excede o limite de dígitos do Python
        raise invalid() from error
    if minimum is not None and value < minimum:
        raise invalid()
    return value
