import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

# AUTOINCREMENT impede reutilizar o id de um chat apagado.
# "activity" é um contador: ordena sem depender da resolução do relógio.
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

Row = dict[str, Any]


class Store:
    def __init__(self, path: str) -> None:
        self._path = path
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as db:
            db.executescript(SCHEMA)

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        """Uma conexão por operação, em uma única transação."""
        db = sqlite3.connect(self._path, timeout=10)
        try:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA foreign_keys = ON")
            with db:
                yield db
        finally:
            db.close()

    def create_chat(self, title: str) -> Row:
        created_at = datetime.now(UTC).isoformat()
        with self._connect() as db:
            cur = db.execute(
                f"INSERT INTO chats (title, created_at, activity) VALUES (?, ?, {NEXT_ACTIVITY})",
                (title, created_at),
            )
            return {"id": cur.lastrowid, "title": title, "created_at": created_at}

    def list_chats(self) -> list[Row]:
        with self._connect() as db:
            rows = db.execute("SELECT id, title, created_at FROM chats ORDER BY activity DESC")
            return [dict(row) for row in rows]

    def get_chat(self, chat_id: int) -> Row | None:
        with self._connect() as db:
            chat = db.execute(
                "SELECT id, title, created_at FROM chats WHERE id = ?", (chat_id,)
            ).fetchone()
            if chat is None:
                return None
            messages = db.execute(
                "SELECT id, role, content FROM messages WHERE chat_id = ? ORDER BY id", (chat_id,)
            )
            return {**dict(chat), "messages": [dict(row) for row in messages]}

    def delete_chat(self, chat_id: int) -> bool:
        with self._connect() as db:
            return db.execute("DELETE FROM chats WHERE id = ?", (chat_id,)).rowcount > 0

    def add_message(self, chat_id: int, role: str, content: str) -> int | None:
        """Grava a mensagem e devolve seu id, ou None se o chat não existe."""
        with self._connect() as db:
            updated = db.execute(
                f"UPDATE chats SET activity = {NEXT_ACTIVITY} WHERE id = ?", (chat_id,)
            )
            if updated.rowcount == 0:
                return None
            return db.execute(
                "INSERT INTO messages (chat_id, role, content) VALUES (?, ?, ?)",
                (chat_id, role, content),
            ).lastrowid
