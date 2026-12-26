"""Datas locais como minutos desde 0001-01-01T00:00 (uma segunda-feira)."""

from datetime import datetime, timedelta

_EPOCH = datetime(1, 1, 1)
_MINUTE = timedelta(minutes=1)


def to_minutes(text: str) -> int:
    """Recebe texto já validado no formato YYYY-MM-DDTHH:MM."""
    return (datetime.fromisoformat(text) - _EPOCH) // _MINUTE


def from_minutes(minutes: int) -> str:
    """Levanta OverflowError fora dos anos 1 a 9999."""
    moment = _EPOCH + timedelta(minutes=minutes)
    return moment.isoformat(timespec="minutes")
