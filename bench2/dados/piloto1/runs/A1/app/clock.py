"""Datas locais e turnos, em minutos inteiros.

Um instante é o número de minutos desde 0001-01-01T00:00, que foi uma
segunda-feira. Assim, instante % WEEK é o minuto dentro da semana.
"""

import re
from datetime import datetime, timedelta
from typing import Any

from .errors import invalid

DAY = 24 * 60
WEEK = 7 * DAY
EPOCH = datetime(1, 1, 1)
END_OF_TIME = (datetime.max - EPOCH) // timedelta(minutes=1)

_DATETIME = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}")
_TIME = re.compile(r"(?:[01][0-9]|2[0-3]):[0-5][0-9]")

Interval = tuple[int, int]


def is_datetime(text: str) -> bool:
    if not _DATETIME.fullmatch(text):
        return False
    try:
        datetime.strptime(text, "%Y-%m-%dT%H:%M")
    except ValueError:
        return False
    return True


def to_minutes(text: str) -> int:
    return (datetime.fromisoformat(text) - EPOCH) // timedelta(minutes=1)


def to_text(minutes: int) -> str:
    if minutes > END_OF_TIME:
        raise invalid()
    return (EPOCH + timedelta(minutes=minutes)).isoformat(timespec="minutes")


def is_time_of_day(text: str) -> bool:
    return _TIME.fullmatch(text) is not None


def _day_minute(text: str) -> int:
    return int(text[:2]) * 60 + int(text[3:])


def week_intervals(shifts: list[dict[str, Any]]) -> list[Interval]:
    """Turnos como intervalos ordenados em [0, WEEK); 422 se inválidos."""
    result: list[Interval] = []
    for shift in shifts:
        start, end = _day_minute(shift["start"]), _day_minute(shift["end"])
        if start == end:
            raise invalid()
        if end < start:
            end += DAY
        start += shift["weekday"] * DAY
        end += shift["weekday"] * DAY
        result.append((start, min(end, WEEK)))
        if end > WEEK:
            result.append((0, end - WEEK))
    result.sort()
    for i in range(1, len(result)):
        if result[i][0] < result[i - 1][1]:
            raise invalid()
    return result


def shift_minutes(intervals: list[Interval], start: int, end: int) -> int:
    """Minutos de turno em [start, end)."""

    def until(moment: int) -> int:
        weeks, rest = divmod(moment, WEEK)
        partial = sum(max(0, min(e, rest) - s) for s, e in intervals)
        return weeks * sum(e - s for s, e in intervals) + partial

    return until(end) - until(start)


def allocate(intervals: list[Interval], earliest: int, duration: int) -> list[Interval]:
    """Distribui duration minutos nos turnos a partir de earliest."""
    weekly = sum(e - s for s, e in intervals)
    base = earliest - earliest % WEEK
    # Evita percorrer milênios quando o resultado não cabe no calendário.
    if base + (duration // weekly - 1) * WEEK > END_OF_TIME:
        raise invalid()
    segments: list[Interval] = []
    while True:
        for shift_start, shift_end in intervals:
            start = max(base + shift_start, earliest)
            end = min(base + shift_end, start + duration)
            if end <= start:
                continue
            if segments and segments[-1][1] == start:
                segments[-1] = (segments[-1][0], end)
            else:
                segments.append((start, end))
            duration -= end - start
            if duration == 0:
                return segments
        base += WEEK
