"""Conexão e esquema do SQLite."""

import sqlite3
from pathlib import Path

SCHEMA = """
CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY,
    sku TEXT NOT NULL,
    sku_key TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    type TEXT NOT NULL CHECK (type IN ('raw', 'made')),
    unit_cost INTEGER
);
CREATE TABLE IF NOT EXISTS bom_items (
    product_id INTEGER NOT NULL REFERENCES products (id),
    version INTEGER NOT NULL,
    position INTEGER NOT NULL,
    component_id INTEGER NOT NULL REFERENCES products (id),
    quantity INTEGER NOT NULL CHECK (quantity >= 1),
    PRIMARY KEY (product_id, version, position)
);
CREATE TABLE IF NOT EXISTS machines (
    id INTEGER PRIMARY KEY,
    name TEXT NOT NULL,
    hourly_rate INTEGER NOT NULL,
    shifts TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS routing_steps (
    product_id INTEGER NOT NULL REFERENCES products (id),
    version INTEGER NOT NULL,
    seq INTEGER NOT NULL,
    machine_id INTEGER NOT NULL REFERENCES machines (id),
    setup_minutes INTEGER NOT NULL,
    minutes_per_unit INTEGER NOT NULL,
    PRIMARY KEY (product_id, version, seq)
);
CREATE TABLE IF NOT EXISTS orders (
    id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES products (id),
    quantity INTEGER NOT NULL CHECK (quantity >= 1),
    due TEXT NOT NULL,
    priority INTEGER NOT NULL,
    status TEXT NOT NULL,
    bom_version INTEGER NOT NULL,
    routing_version INTEGER NOT NULL
);
-- order_id e produced só existem em lotes produzidos. Os seriais de um lote
-- são exatamente 1..produced, por isso não precisam de tabela própria.
CREATE TABLE IF NOT EXISTS lots (
    id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES products (id),
    lot TEXT NOT NULL,
    at TEXT NOT NULL,
    on_hand INTEGER NOT NULL,
    reserved INTEGER NOT NULL DEFAULT 0,
    blocked INTEGER NOT NULL DEFAULT 0,
    unit_cost INTEGER NOT NULL,
    order_id INTEGER UNIQUE REFERENCES orders (id),
    produced INTEGER,
    UNIQUE (product_id, lot),
    CHECK (reserved >= 0 AND on_hand >= reserved)
);
CREATE TABLE IF NOT EXISTS adjustments (
    id INTEGER PRIMARY KEY,
    lot_id INTEGER NOT NULL REFERENCES lots (id),
    delta INTEGER NOT NULL,
    reason TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS reservations (
    order_id INTEGER NOT NULL REFERENCES orders (id),
    lot_id INTEGER NOT NULL REFERENCES lots (id),
    quantity INTEGER NOT NULL,
    PRIMARY KEY (order_id, lot_id)
);
CREATE TABLE IF NOT EXISTS consumptions (
    order_id INTEGER NOT NULL REFERENCES orders (id),
    lot_id INTEGER NOT NULL REFERENCES lots (id),
    quantity INTEGER NOT NULL,
    PRIMARY KEY (order_id, lot_id)
);
CREATE INDEX IF NOT EXISTS consumptions_lot ON consumptions (lot_id);
CREATE TABLE IF NOT EXISTS sessions (
    id INTEGER PRIMARY KEY,
    order_id INTEGER NOT NULL REFERENCES orders (id),
    seq INTEGER NOT NULL,
    machine_id INTEGER NOT NULL REFERENCES machines (id),
    operator TEXT NOT NULL,
    operator_key TEXT NOT NULL,
    rework INTEGER NOT NULL,
    status TEXT NOT NULL,
    started_at TEXT NOT NULL,
    last_event_at TEXT NOT NULL,
    finished_at TEXT,
    worked_minutes INTEGER,
    good INTEGER,
    scrap INTEGER
);
CREATE INDEX IF NOT EXISTS sessions_order ON sessions (order_id);
CREATE INDEX IF NOT EXISTS sessions_machine ON sessions (machine_id);
CREATE UNIQUE INDEX IF NOT EXISTS open_operator ON sessions (operator_key)
    WHERE status IN ('running', 'paused');
CREATE UNIQUE INDEX IF NOT EXISTS open_machine ON sessions (machine_id)
    WHERE status IN ('running', 'paused');
-- Trechos trabalhados, em minutos desde 0001-01-01T00:00 (ver clock.py).
CREATE TABLE IF NOT EXISTS work_intervals (
    session_id INTEGER NOT NULL REFERENCES sessions (id),
    start INTEGER NOT NULL,
    end INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS work_intervals_session ON work_intervals (session_id);
CREATE TABLE IF NOT EXISTS session_reasons (
    id INTEGER PRIMARY KEY,
    session_id INTEGER NOT NULL REFERENCES sessions (id),
    event TEXT NOT NULL,
    reason TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS inspections (
    id INTEGER PRIMARY KEY,
    lot_id INTEGER NOT NULL REFERENCES lots (id),
    piece INTEGER NOT NULL,
    result TEXT NOT NULL,
    inspector TEXT NOT NULL,
    at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS inspections_piece ON inspections (lot_id, piece);
CREATE TABLE IF NOT EXISTS idempotency (
    key TEXT PRIMARY KEY,
    route TEXT NOT NULL,
    body_hash TEXT NOT NULL,
    status INTEGER NOT NULL,
    content_type TEXT NOT NULL,
    response BLOB NOT NULL
);
"""


def connect(path: str) -> sqlite3.Connection:
    """Abre uma conexão em autocommit; as transações são explícitas."""
    conn = sqlite3.connect(path, timeout=30, isolation_level=None, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA foreign_keys = ON")
    return conn


def init_db(path: str) -> None:
    Path(path).parent.mkdir(parents=True, exist_ok=True)
    conn = connect(path)
    try:
        conn.execute("PRAGMA journal_mode = WAL")
        conn.executescript(f"BEGIN IMMEDIATE; {SCHEMA} COMMIT;")
    finally:
        conn.close()
