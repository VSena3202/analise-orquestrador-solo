"""Validação de corpo, parâmetros de consulta e ids da URL."""

import json
import re
import sqlite3
from collections.abc import Collection
from typing import Any

from .clock import is_datetime, is_time_of_day
from .errors import invalid, not_found

MAX_INT = 2**63 - 1
_URL_ID = re.compile(r"[1-9][0-9]{0,18}")
_URL_INT = re.compile(r"-?[0-9]{1,19}")


def _reject_constant(name: str) -> Any:
    raise ValueError(name)


def parse_json(body: bytes) -> Any:
    """Lê JSON estrito; ValueError se inválido."""
    try:
        return json.loads(body.decode("utf-8"), parse_constant=_reject_constant)
    except RecursionError as exc:
        raise ValueError("JSON profundo demais") from exc


def as_object(value: Any) -> dict[str, Any]:
    if not isinstance(value, dict):
        raise invalid()
    return value


def integer(data: dict[str, Any], field: str, minimum: int = -MAX_INT, top: int = MAX_INT) -> int:
    value = data.get(field)
    # type() e não isinstance(): bool é subclasse de int.
    if type(value) is not int or not minimum <= value <= top:
        raise invalid()
    return value


def clean_text(value: Any) -> str:
    if not isinstance(value, str):
        raise invalid()
    text = value.strip()
    try:
        text.encode("utf-8")  # substitutos isolados não podem ser gravados
    except UnicodeEncodeError:
        raise invalid() from None
    if not text:
        raise invalid()
    return text


def text(data: dict[str, Any], field: str) -> str:
    return clean_text(data.get(field))


def choice(data: dict[str, Any], field: str, options: Collection[str]) -> str:
    value = data.get(field)
    if not isinstance(value, str) or value not in options:
        raise invalid()
    return value


def moment(data: dict[str, Any], field: str) -> str:
    value = data.get(field)
    if not isinstance(value, str) or not is_datetime(value):
        raise invalid()
    return value


def time_of_day(data: dict[str, Any], field: str) -> str:
    value = data.get(field)
    if not isinstance(value, str) or not is_time_of_day(value):
        raise invalid()
    return value


def items(data: dict[str, Any], field: str, minimum: int = 0) -> list[Any]:
    value = data.get(field)
    if not isinstance(value, list) or len(value) < minimum:
        raise invalid()
    return value


def query_int(query: dict[str, str], field: str, minimum: int = -MAX_INT) -> int:
    raw = query.get(field, "")
    if not _URL_INT.fullmatch(raw) or not minimum <= int(raw) <= MAX_INT:
        raise invalid()
    return int(raw)


def url_id(raw: str) -> int:
    if not _URL_ID.fullmatch(raw) or int(raw) > MAX_INT:
        raise not_found()
    return int(raw)


def fetch(conn: sqlite3.Connection, table: str, row_id: int) -> sqlite3.Row | None:
    row: sqlite3.Row | None = conn.execute(
        f"SELECT * FROM {table} WHERE id = ?", (row_id,)
    ).fetchone()
    return row


def url_row(conn: sqlite3.Connection, table: str, raw_id: str) -> sqlite3.Row:
    """Registro citado na URL; 404 se não existe."""
    row = fetch(conn, table, url_id(raw_id))
    if row is None:
        raise not_found()
    return row


def body_row(conn: sqlite3.Connection, table: str, data: dict[str, Any], field: str) -> sqlite3.Row:
    """Registro citado no corpo; 422 se não existe."""
    row = fetch(conn, table, integer(data, field))
    if row is None:
        raise invalid()
    return row
