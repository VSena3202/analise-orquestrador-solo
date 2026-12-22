import sqlite3
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

# "activity" é um contador, não um relógio: ordena sem empates nem saltos de hora.
# AUTOINCREMENT garante que o id de um chat apagado nunca seja reutilizado.
SCHEMA = """
CREATE TABLE IF NOT EXISTS chats (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    title TEXT NOT NULL,
    created_at TEXT NOT NULL,
    activity INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS messages (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    chat_id INTEGER NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
    role TEXT NOT NULL CHECK (role IN ('user', 'assistant')),
    content TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS messages_by_chat ON messages(chat_id, id);
"""

NEXT_ACTIVITY = "(SELECT COALESCE(MAX(activity), 0) + 1 FROM chats)"


class Database:
    """Uma conexão, usada apenas a partir do event loop; as consultas são curtas."""

    def __init__(self, path: str) -> None:
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        self._conn = sqlite3.connect(path, check_same_thread=False)
        self._conn.row_factory = sqlite3.Row
        self._conn.execute("PRAGMA foreign_keys = ON")
        self._conn.executescript(SCHEMA)

    def close(self) -> None:
        self._conn.close()

    def create_chat(self, title: str) -> dict[str, Any]:
        created_at = datetime.now(UTC).isoformat()
        with self._conn:
            cursor = self._conn.execute(
                "INSERT INTO chats (title, created_at, activity) "
                f"VALUES (?, ?, {NEXT_ACTIVITY})",
                (title, created_at),
            )
        return {"id": cursor.lastrowid, "title": title, "created_at": created_at}

    def list_chats(self) -> list[dict[str, Any]]:
        rows = self._conn.execute(
            "SELECT id, title, created_at FROM chats ORDER BY activity DESC, id DESC"
        )
        return [dict(row) for row in rows]

    def get_chat(self, chat_id: int) -> dict[str, Any] | None:
        row = self._conn.execute(
            "SELECT id, title, created_at FROM chats WHERE id = ?", (chat_id,)
        ).fetchone()
        return dict(row) if row else None

    def delete_chat(self, chat_id: int) -> bool:
        with self._conn:
            cursor = self._conn.execute("DELETE FROM chats WHERE id = ?", (chat_id,))
        return cursor.rowcount > 0

    def list_messages(self, chat_id: int) -> list[dict[str, Any]]:
        rows = self._conn.execute(
            "SELECT id, role, content FROM messages WHERE chat_id = ? ORDER BY id", (chat_id,)
        )
        return [dict(row) for row in rows]

    def add_message(self, chat_id: int, role: str, content: str) -> int:
        with self._conn:
            cursor = self._conn.execute(
                "INSERT INTO messages (chat_id, role, content) VALUES (?, ?, ?)",
                (chat_id, role, content),
            )
            self._conn.execute(
                f"UPDATE chats SET activity = {NEXT_ACTIVITY} WHERE id = ?", (chat_id,)
            )
        assert cursor.lastrowid is not None
        return cursor.lastrowid
