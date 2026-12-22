import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

# "activity" é um contador crescente: ordena por atividade sem depender da
# resolução do relógio. AUTOINCREMENT impede o reuso de ids apagados.
SCHEMA = """
CREATE TABLE IF NOT EXISTS chats (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    created_at TEXT NOT NULL,
    activity INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_chats_activity ON chats(activity);
CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant')),
    content TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_messages_chat ON messages(chat_id, id);
"""

NEXT_ACTIVITY = "(SELECT COALESCE(MAX(activity), 0) + 1 FROM chats)"


class Database:
    def __init__(self, path: str) -> None:
        self._path = path
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as conn:
            conn.execute("PRAGMA journal_mode = WAL")
            conn.executescript(SCHEMA)

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(self._path)
        try:
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA foreign_keys = ON")
            with conn:  # commit no sucesso, rollback em exceção
                yield conn
        finally:
            conn.close()

    def create_chat(self, title: str) -> dict[str, Any]:
        created_at = datetime.now(UTC).isoformat()
        with self._connect() as conn:
            cur = conn.execute(
                f"INSERT INTO chats (title, created_at, activity) VALUES (?, ?, {NEXT_ACTIVITY})",
                (title, created_at),
            )
        return {"id": cur.lastrowid, "title": title, "created_at": created_at}

    def list_chats(self) -> list[dict[str, Any]]:
        with self._connect() as conn:
            rows = conn.execute("SELECT id, title, created_at FROM chats ORDER BY activity DESC")
            return [dict(row) for row in rows]

    def get_chat(self, chat_id: int) -> dict[str, Any] | None:
        with self._connect() as conn:
            row = conn.execute(
                "SELECT id, title, created_at FROM chats WHERE id = ?", (chat_id,)
            ).fetchone()
        return dict(row) if row else None

    def delete_chat(self, chat_id: int) -> None:
        with self._connect() as conn:
            conn.execute("DELETE FROM chats WHERE id = ?", (chat_id,))

    def list_messages(self, chat_id: int) -> list[dict[str, Any]]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT id, role, content FROM messages WHERE chat_id = ? ORDER BY id", (chat_id,)
            )
            return [dict(row) for row in rows]

    def add_message(self, chat_id: int, role: str, content: str) -> int | None:
        """Grava a mensagem e devolve seu id, ou None se o chat não existe mais."""
        with self._connect() as conn:
            updated = conn.execute(
                f"UPDATE chats SET activity = {NEXT_ACTIVITY} WHERE id = ?", (chat_id,)
            )
            if updated.rowcount == 0:
                return None
            return conn.execute(
                "INSERT INTO messages (chat_id, role, content) VALUES (?, ?, ?)",
                (chat_id, role, content),
            ).lastrowid
