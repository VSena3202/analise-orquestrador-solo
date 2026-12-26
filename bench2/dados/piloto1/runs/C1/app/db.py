"""Conexão e esquema do SQLite."""

import sqlite3
from pathlib import Path

SCHEMA = """
CREATE TABLE IF NOT EXISTS products (
    id INTEGER PRIMARY KEY,
    sku TEXT NOT NULL,
    sku_key TEXT NOT NULL UNIQUE,
    name TEXT NOT NULL,
    type TEXT NOT NULL,
    unit_cost INTEGER
);
CREATE TABLE IF NOT EXISTS bom_items (
    product_id INTEGER NOT NULL REFERENCES products (id),
    version INTEGER NOT NULL,
    position INTEGER NOT NULL,
    component_id INTEGER NOT NULL REFERENCES products (id),
    quantity INTEGER NOT NULL,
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
    quantity INTEGER NOT NULL,
    due TEXT NOT NULL,
    priority INTEGER NOT NULL,
    status TEXT NOT NULL,
    bom_version INTEGER NOT NULL,
    routing_version INTEGER NOT NULL
);
-- unit_cost é TEXT: o custo de um lote produzido pode passar de 64 bits.
-- order_id e produced só existem em lotes produzidos. Os seriais de um lote são
-- implícitos: vão de 1 até produced.
CREATE TABLE IF NOT EXISTS lots (
    id INTEGER PRIMARY KEY,
    product_id INTEGER NOT NULL REFERENCES products (id),
    lot TEXT NOT NULL,
    at TEXT NOT NULL,
    on_hand INTEGER NOT NULL,
    reserved INTEGER NOT NULL DEFAULT 0,
    blocked INTEGER NOT NULL DEFAULT 0,
    unit_cost TEXT NOT NULL,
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
-- Material separado para a ordem: reservado (consumed = 0) ou já consumido.
CREATE TABLE IF NOT EXISTS order_materials (
    order_id INTEGER NOT NULL REFERENCES orders (id),
    lot_id INTEGER NOT NULL REFERENCES lots (id),
    quantity INTEGER NOT NULL,
    consumed INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (order_id, lot_id)
);
CREATE INDEX IF NOT EXISTS order_materials_lot ON order_materials (lot_id);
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
    scrap INTEGER,
    pause_reason TEXT,
    reverse_reason TEXT
);
CREATE INDEX IF NOT EXISTS sessions_order ON sessions (order_id, seq);
CREATE INDEX IF NOT EXISTS sessions_machine ON sessions (machine_id, status);
CREATE UNIQUE INDEX IF NOT EXISTS sessions_open_operator
    ON sessions (operator_key) WHERE status IN ('running', 'paused');
CREATE UNIQUE INDEX IF NOT EXISTS sessions_open_machine
    ON sessions (machine_id) WHERE status IN ('running', 'paused');
-- Trechos trabalhados, sem pausas. end_at é nulo no trecho em andamento.
CREATE TABLE IF NOT EXISTS work_periods (
    id INTEGER PRIMARY KEY,
    session_id INTEGER NOT NULL REFERENCES sessions (id),
    start_at TEXT NOT NULL,
    end_at TEXT
);
CREATE INDEX IF NOT EXISTS work_periods_session ON work_periods (session_id);
CREATE TABLE IF NOT EXISTS inspections (
    id INTEGER PRIMARY KEY,
    lot_id INTEGER NOT NULL REFERENCES lots (id),
    piece INTEGER NOT NULL,
    result TEXT NOT NULL,
    inspector TEXT NOT NULL,
    at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS inspections_piece ON inspections (lot_id, piece, id);
CREATE TABLE IF NOT EXISTS idempotency (
    key TEXT PRIMARY KEY,
    path TEXT NOT NULL,
    fingerprint TEXT NOT NULL,
    status INTEGER NOT NULL,
    response TEXT NOT NULL
);
"""


def connect(path: str) -> sqlite3.Connection:
    Path(path).expanduser().parent.mkdir(parents=True, exist_ok=True)
    # As transações são abertas explicitamente; o acesso é serializado em app.http.
    db = sqlite3.connect(
        str(Path(path).expanduser()), timeout=30, isolation_level=None, check_same_thread=False
    )
    db.row_factory = sqlite3.Row
    db.execute("PRAGMA journal_mode = WAL")
    # Com WAL, NORMAL resiste à queda do processo; só a falta de energia pode perder os
    # últimos commits, sem corromper o banco.
    db.execute("PRAGMA synchronous = NORMAL")
    db.execute("PRAGMA foreign_keys = ON")
    db.executescript(f"BEGIN IMMEDIATE; {SCHEMA} COMMIT;")
    return db
