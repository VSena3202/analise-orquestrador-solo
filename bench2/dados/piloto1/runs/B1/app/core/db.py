"""Conexões, transações e esquema do SQLite."""

import os
import sqlite3
import threading
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path

_DEFAULT_PATH = "data/app.db"
_BUSY_SECONDS = 30
_write_lock = threading.Lock()

_SCHEMA = """
CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    sku TEXT NOT NULL,
    sku_key TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    type TEXT NOT NULL CHECK (type IN ('raw', 'made')),
    unit_cost INTEGER CHECK (unit_cost >= 0),
    CHECK ((type = 'raw') = (unit_cost IS NOT NULL))
) STRICT;

CREATE TABLE IF NOT EXISTS bom_versions (
    product_id INTEGER NOT NULL REFERENCES products(id),
    version INTEGER NOT NULL CHECK (version >= 1),
    PRIMARY KEY (product_id, version)
) STRICT;

CREATE TABLE IF NOT EXISTS bom_items (
    product_id INTEGER NOT NULL,
    version INTEGER NOT NULL,
    position INTEGER NOT NULL CHECK (position >= 0),
    component_id INTEGER NOT NULL REFERENCES products(id),
    quantity INTEGER NOT NULL CHECK (quantity >= 1),
    PRIMARY KEY (product_id, version, position),
    UNIQUE (product_id, version, component_id),
    FOREIGN KEY (product_id, version) REFERENCES bom_versions(product_id, version)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_bom_items_component ON bom_items(component_id);

CREATE TABLE IF NOT EXISTS machines (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    hourly_rate INTEGER NOT NULL CHECK (hourly_rate >= 0)
) STRICT;

CREATE TABLE IF NOT EXISTS machine_shifts (
    machine_id INTEGER NOT NULL REFERENCES machines(id),
    position INTEGER NOT NULL CHECK (position >= 0),
    weekday INTEGER NOT NULL CHECK (weekday BETWEEN 0 AND 6),
    start TEXT NOT NULL,
    "end" TEXT NOT NULL,
    PRIMARY KEY (machine_id, position),
    CHECK (start <> "end")
) STRICT;

CREATE TABLE IF NOT EXISTS routing_versions (
    product_id INTEGER NOT NULL REFERENCES products(id),
    version INTEGER NOT NULL CHECK (version >= 1),
    PRIMARY KEY (product_id, version)
) STRICT;

CREATE TABLE IF NOT EXISTS routing_steps (
    product_id INTEGER NOT NULL,
    version INTEGER NOT NULL,
    seq INTEGER NOT NULL CHECK (seq >= 1),
    machine_id INTEGER NOT NULL REFERENCES machines(id),
    setup_minutes INTEGER NOT NULL CHECK (setup_minutes >= 0),
    minutes_per_unit INTEGER NOT NULL CHECK (minutes_per_unit >= 1),
    PRIMARY KEY (product_id, version, seq),
    FOREIGN KEY (product_id, version) REFERENCES routing_versions(product_id, version)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_routing_steps_machine ON routing_steps(machine_id);

CREATE TABLE IF NOT EXISTS orders (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    product_id INTEGER NOT NULL REFERENCES products(id),
    quantity INTEGER NOT NULL CHECK (quantity >= 1),
    due TEXT NOT NULL,
    priority INTEGER NOT NULL CHECK (priority BETWEEN 1 AND 5),
    status TEXT NOT NULL
        CHECK (status IN ('draft', 'released', 'in_progress', 'done', 'cancelled')),
    bom_version INTEGER NOT NULL,
    routing_version INTEGER NOT NULL,
    FOREIGN KEY (product_id, bom_version) REFERENCES bom_versions(product_id, version),
    FOREIGN KEY (product_id, routing_version)
        REFERENCES routing_versions(product_id, version)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_orders_product ON orders(product_id);
CREATE INDEX IF NOT EXISTS ix_orders_status ON orders(status);

CREATE TABLE IF NOT EXISTS lots (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    product_id INTEGER NOT NULL REFERENCES products(id),
    code TEXT NOT NULL,
    at TEXT NOT NULL,
    on_hand INTEGER NOT NULL,
    reserved INTEGER NOT NULL,
    blocked INTEGER NOT NULL CHECK (blocked IN (0, 1)),
    unit_cost INTEGER NOT NULL CHECK (unit_cost >= 0),
    order_id INTEGER UNIQUE REFERENCES orders(id),
    UNIQUE (product_id, code),
    CHECK (on_hand >= reserved AND reserved >= 0)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_lots_fifo ON lots(product_id, at, id);

CREATE TABLE IF NOT EXISTS stock_adjustments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    lot_id INTEGER NOT NULL REFERENCES lots(id),
    delta INTEGER NOT NULL CHECK (delta <> 0),
    reason TEXT NOT NULL
) STRICT;
CREATE INDEX IF NOT EXISTS ix_stock_adjustments_lot ON stock_adjustments(lot_id);

CREATE TABLE IF NOT EXISTS reservations (
    order_id INTEGER NOT NULL REFERENCES orders(id),
    lot_id INTEGER NOT NULL REFERENCES lots(id),
    quantity INTEGER NOT NULL CHECK (quantity >= 1),
    PRIMARY KEY (order_id, lot_id)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_reservations_lot ON reservations(lot_id);

CREATE TABLE IF NOT EXISTS consumptions (
    order_id INTEGER NOT NULL REFERENCES orders(id),
    lot_id INTEGER NOT NULL REFERENCES lots(id),
    quantity INTEGER NOT NULL CHECK (quantity >= 1),
    PRIMARY KEY (order_id, lot_id)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_consumptions_lot ON consumptions(lot_id);

CREATE TABLE IF NOT EXISTS sessions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id INTEGER NOT NULL REFERENCES orders(id),
    seq INTEGER NOT NULL CHECK (seq >= 1),
    machine_id INTEGER NOT NULL REFERENCES machines(id),
    operator TEXT NOT NULL,
    operator_key TEXT NOT NULL,
    rework INTEGER NOT NULL CHECK (rework IN (0, 1)),
    status TEXT NOT NULL CHECK (status IN ('running', 'paused', 'finished', 'reversed')),
    started_at TEXT NOT NULL,
    last_event_at TEXT NOT NULL,
    finished_at TEXT,
    worked_minutes INTEGER CHECK (worked_minutes >= 0),
    good INTEGER CHECK (good >= 0),
    scrap INTEGER CHECK (scrap >= 0),
    reverse_reason TEXT,
    CHECK ((status IN ('running', 'paused')) = (finished_at IS NULL)),
    CHECK ((finished_at IS NULL) = (worked_minutes IS NULL)),
    CHECK ((finished_at IS NULL) = (good IS NULL)),
    CHECK ((finished_at IS NULL) = (scrap IS NULL))
) STRICT;
CREATE UNIQUE INDEX IF NOT EXISTS ux_sessions_open_operator
    ON sessions(operator_key) WHERE status IN ('running', 'paused');
CREATE UNIQUE INDEX IF NOT EXISTS ux_sessions_open_machine
    ON sessions(machine_id) WHERE status IN ('running', 'paused');
CREATE INDEX IF NOT EXISTS ix_sessions_order ON sessions(order_id, seq);
CREATE INDEX IF NOT EXISTS ix_sessions_machine ON sessions(machine_id, finished_at);

CREATE TABLE IF NOT EXISTS session_segments (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id INTEGER NOT NULL REFERENCES sessions(id),
    start TEXT NOT NULL,
    "end" TEXT,
    CHECK ("end" >= start)
) STRICT;
CREATE INDEX IF NOT EXISTS ix_session_segments_session ON session_segments(session_id);
CREATE UNIQUE INDEX IF NOT EXISTS ux_session_segments_open
    ON session_segments(session_id) WHERE "end" IS NULL;

CREATE TABLE IF NOT EXISTS session_events (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    session_id INTEGER NOT NULL REFERENCES sessions(id),
    kind TEXT NOT NULL,
    at TEXT,
    reason TEXT
) STRICT;
CREATE INDEX IF NOT EXISTS ix_session_events_session ON session_events(session_id);

CREATE TABLE IF NOT EXISTS inspections (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    order_id INTEGER NOT NULL REFERENCES orders(id),
    piece INTEGER NOT NULL CHECK (piece >= 1),
    result TEXT NOT NULL CHECK (result IN ('approved', 'rejected')),
    inspector TEXT NOT NULL,
    at TEXT NOT NULL
) STRICT;
CREATE INDEX IF NOT EXISTS ix_inspections_piece ON inspections(order_id, piece);

CREATE TABLE IF NOT EXISTS serial_status (
    order_id INTEGER NOT NULL REFERENCES orders(id),
    piece INTEGER NOT NULL CHECK (piece >= 1),
    status TEXT NOT NULL CHECK (status IN ('approved', 'rejected')),
    PRIMARY KEY (order_id, piece)
) STRICT;

CREATE TABLE IF NOT EXISTS idempotency (
    key TEXT PRIMARY KEY,
    method TEXT NOT NULL,
    path TEXT NOT NULL,
    body_hash TEXT NOT NULL,
    status INTEGER NOT NULL,
    content_type TEXT NOT NULL,
    response BLOB NOT NULL
) STRICT;
"""


def db_path_from_env() -> str:
    return os.environ.get("DB_PATH") or _DEFAULT_PATH


def connect(path: str) -> sqlite3.Connection:
    conn = sqlite3.connect(path, timeout=_BUSY_SECONDS, isolation_level=None)
    try:
        conn.row_factory = sqlite3.Row
        conn.execute(f"PRAGMA busy_timeout = {_BUSY_SECONDS * 1000}")
        conn.execute("PRAGMA foreign_keys = ON")
        conn.execute("PRAGMA journal_mode = WAL")
        conn.execute("PRAGMA synchronous = FULL")
    except BaseException:
        conn.close()
        raise
    return conn


def init_db(path: str) -> None:
    """Cria a pasta e o esquema; pode ser chamada várias vezes."""
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    with _write_lock:
        conn = connect(path)
        try:
            conn.executescript(f"BEGIN IMMEDIATE;\n{_SCHEMA}\nCOMMIT;")
        finally:
            conn.close()


@contextmanager
def _transaction(path: str, begin: str) -> Iterator[sqlite3.Connection]:
    conn = connect(path)
    try:
        conn.execute(begin)
        try:
            yield conn
            conn.execute("COMMIT")
        except BaseException:
            if conn.in_transaction:
                conn.execute("ROLLBACK")
            raise
    finally:
        conn.close()


@contextmanager
def read_tx(path: str) -> Iterator[sqlite3.Connection]:
    with _transaction(path, "BEGIN") as conn:
        yield conn


@contextmanager
def write_tx(path: str) -> Iterator[sqlite3.Connection]:
    with _write_lock, _transaction(path, "BEGIN IMMEDIATE") as conn:
        yield conn
