"""Persistência em SQLite. Cada operação abre e fecha a própria conexão."""

import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import TypedDict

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
    role TEXT NOT NULL,
    content TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS messages_chat ON messages(chat_id);
"""

NEXT_ACTIVITY = "(SELECT COALESCE(MAX(activity), 0) + 1 FROM chats)"


class Chat(TypedDict):
    id: int
    title: str
    created_at: str


class Message(TypedDict):
    id: int
    role: str
    content: str


class ChatDetail(Chat):
    messages: list[Message]


class Database:
    def __init__(self, path: str) -> None:
        self.path = path

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        conn = sqlite3.connect(self.path)
        try:
            conn.execute("PRAGMA foreign_keys = ON")
            with conn:
                yield conn
        finally:
            conn.close()

    def init(self) -> None:
        Path(self.path).parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as conn:
            conn.executescript(SCHEMA)

    def create_chat(self, title: str) -> Chat:
        created_at = datetime.now(UTC).isoformat()
        with self._connect() as conn:
            cursor = conn.execute(
                "INSERT INTO chats (title, created_at, activity) "
                f"VALUES (?, ?, {NEXT_ACTIVITY})",
                (title, created_at),
            )
            assert cursor.lastrowid is not None
            return Chat(id=cursor.lastrowid, title=title, created_at=created_at)

    def list_chats(self) -> list[Chat]:
        with self._connect() as conn:
            rows = conn.execute(
                "SELECT id, title, created_at FROM chats ORDER BY activity DESC"
            ).fetchall()
        return [Chat(id=r[0], title=r[1], created_at=r[2]) for r in rows]

    def get_chat(self, chat_id: int) -> ChatDetail | None:
        with self._connect() as conn:
            chat = conn.execute(
                "SELECT id, title, created_at FROM chats WHERE id = ?", (chat_id,)
            ).fetchone()
            if chat is None:
                return None
            rows = conn.execute(
                "SELECT id, role, content FROM messages WHERE chat_id = ? ORDER BY id",
                (chat_id,),
            ).fetchall()
        messages = [Message(id=r[0], role=r[1], content=r[2]) for r in rows]
        return ChatDetail(id=chat[0], title=chat[1], created_at=chat[2], messages=messages)

    def add_message(self, chat_id: int, role: str, content: str) -> int:
        with self._connect() as conn:
            cursor = conn.execute(
                "INSERT INTO messages (chat_id, role, content) VALUES (?, ?, ?)",
                (chat_id, role, content),
            )
            conn.execute(f"UPDATE chats SET activity = {NEXT_ACTIVITY} WHERE id = ?", (chat_id,))
            assert cursor.lastrowid is not None
            return cursor.lastrowid

    def delete_chat(self, chat_id: int) -> bool:
        with self._connect() as conn:
            return conn.execute("DELETE FROM chats WHERE id = ?", (chat_id,)).rowcount > 0
