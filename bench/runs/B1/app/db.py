"""SQLite com conexão curta por operação, executada numa única thread dedicada."""

import asyncio
import sqlite3
from collections.abc import Callable, Iterator
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing, contextmanager
from datetime import UTC, datetime
from pathlib import Path
from typing import Any

Row = dict[str, Any]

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
CREATE INDEX IF NOT EXISTS messages_chat ON messages(chat_id, id);
"""
# Maior valor atual + 1, calculado dentro da própria escrita: ordem sem empates.
NEXT_ACTIVITY = "(SELECT COALESCE(MAX(activity), 0) + 1 FROM chats)"


class Database:
    def __init__(self, path: str) -> None:
        self.path = path
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        with self._connect() as conn:
            conn.execute("PRAGMA journal_mode=WAL")
            conn.executescript(SCHEMA)
        self._pool = ThreadPoolExecutor(max_workers=1, thread_name_prefix="db")

    async def run[*A, T](self, fn: Callable[[*A], T], *args: *A) -> T:
        return await asyncio.get_running_loop().run_in_executor(self._pool, fn, *args)

    def close(self) -> None:
        self._pool.shutdown()

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        with closing(sqlite3.connect(self.path, timeout=5)) as conn:
            conn.row_factory = sqlite3.Row
            conn.execute("PRAGMA foreign_keys=ON")
            conn.execute("PRAGMA busy_timeout=5000")
            with conn:
                yield conn

    def create_chat(self, title: str) -> Row:
        created_at = datetime.now(UTC).isoformat()
        with self._connect() as conn:
            cursor = conn.execute(
                f"INSERT INTO chats (title, created_at, activity) VALUES (?, ?, {NEXT_ACTIVITY})",
                (title, created_at),
            )
            return {"id": cursor.lastrowid, "title": title, "created_at": created_at}

    def list_chats(self) -> list[Row]:
        with self._connect() as conn:
            rows = conn.execute("SELECT id, title, created_at FROM chats ORDER BY activity DESC")
            return [dict(row) for row in rows]

    def get_chat(self, chat_id: int) -> Row | None:
        with self._connect() as conn:
            chat = conn.execute(
                "SELECT id, title, created_at FROM chats WHERE id = ?", (chat_id,)
            ).fetchone()
            if chat is None:
                return None
            rows = conn.execute(
                "SELECT id, role, content FROM messages WHERE chat_id = ? ORDER BY id", (chat_id,)
            )
            return {**dict(chat), "messages": [dict(row) for row in rows]}

    def delete_chat(self, chat_id: int) -> bool:
        with self._connect() as conn:
            return conn.execute("DELETE FROM chats WHERE id = ?", (chat_id,)).rowcount > 0

    def add_message(self, chat_id: int, role: str, content: str) -> int | None:
        """Salva a mensagem e devolve o id; None se o chat não existe."""
        with self._connect() as conn:
            touched = conn.execute(
                f"UPDATE chats SET activity = {NEXT_ACTIVITY} WHERE id = ?", (chat_id,)
            )
            if touched.rowcount == 0:
                return None
            return conn.execute(
                "INSERT INTO messages (chat_id, role, content) VALUES (?, ?, ?)",
                (chat_id, role, content),
            ).lastrowid

    def add_user_message(self, chat_id: int, content: str) -> list[dict[str, str]] | None:
        """Salva a mensagem do usuário e devolve o histórico completo para o LLM."""
        if self.add_message(chat_id, "user", content) is None:
            return None
        chat = self.get_chat(chat_id)
        if chat is None:
            return None
        return [{"role": m["role"], "content": m["content"]} for m in chat["messages"]]
