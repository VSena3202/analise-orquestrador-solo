"""Tempo em minutos inteiros e calendário semanal de turnos.

O minuto zero é 0001-01-01T00:00, uma segunda-feira. Por isso o resto da divisão
por WEEK já é a posição dentro da semana.
"""

import re
from collections.abc import Iterable, Iterator
from datetime import datetime, timedelta

DAY = 24 * 60
WEEK = 7 * DAY
EPOCH = datetime(1, 1, 1)
MINUTE = timedelta(minutes=1)
LAST_MINUTE = (datetime(9999, 12, 31, 23, 59) - EPOCH) // MINUTE

_DATETIME = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}")
_CLOCK = re.compile(r"([01][0-9]|2[0-3]):([0-5][0-9])")

Interval = tuple[int, int]


def parse_minutes(text: str) -> int | None:
    if not _DATETIME.fullmatch(text):
        return None
    try:
        return (datetime.fromisoformat(text) - EPOCH) // MINUTE
    except ValueError:
        return None


def to_minutes(text: str) -> int:
    minutes = parse_minutes(text)
    if minutes is None:
        raise ValueError(text)
    return minutes


def format_minutes(minutes: int) -> str:
    return (EPOCH + minutes * MINUTE).isoformat(timespec="minutes")


def parse_clock(text: str) -> int | None:
    match = _CLOCK.fullmatch(text)
    return int(match[1]) * 60 + int(match[2]) if match else None


def weekly_intervals(shifts: Iterable[tuple[int, int, int]]) -> list[Interval] | None:
    """Converte (weekday, início, fim) em intervalos ordenados dentro da semana.

    O turno que passa de domingo para segunda é dividido em dois. Devolve None se
    houver turno vazio ou sobreposição.
    """
    parts: list[Interval] = []
    for weekday, start, end in shifts:
        if start == end:
            return None
        begin = weekday * DAY + start
        finish = weekday * DAY + end + (DAY if end < start else 0)
        parts.append((begin, min(finish, WEEK)))
        if finish > WEEK:
            parts.append((0, finish - WEEK))
    parts.sort()
    if any(a[1] > b[0] for a, b in zip(parts, parts[1:], strict=False)):
        return None
    return parts


def _minutes_until(weekly: list[Interval], moment: int) -> int:
    weeks, offset = divmod(moment, WEEK)
    full = sum(end - start for start, end in weekly)
    return weeks * full + sum(max(0, min(end, offset) - start) for start, end in weekly)


def planned_minutes(weekly: list[Interval], start: int, end: int) -> int:
    return _minutes_until(weekly, end) - _minutes_until(weekly, start)


def _occurrences(weekly: list[Interval], moment: int) -> Iterator[Interval]:
    """Turnos a partir de `moment`, sem fim."""
    base = moment // WEEK * WEEK
    while True:
        for start, end in weekly:
            if base + end > moment:
                yield max(base + start, moment), base + end
        base += WEEK


def allocate(weekly: list[Interval], earliest: int, duration: int) -> list[Interval] | None:
    """Ocupa `duration` minutos de turno; None se passar do fim do calendário."""
    if not weekly or duration > LAST_MINUTE:
        return None
    segments: list[Interval] = []
    for start, limit in _occurrences(weekly, earliest):
        end = min(limit, start + duration)
        if end > LAST_MINUTE:
            return None
        if segments and segments[-1][1] == start:
            segments[-1] = (segments[-1][0], end)
        else:
            segments.append((start, end))
        duration -= end - start
        if duration == 0:
            break
    return segments
