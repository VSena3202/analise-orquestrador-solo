"""M1: produtos, estrutura e explosão de materiais."""

import sqlite3
from typing import Any

from .core import Context, get, post
from .errors import conflict, invalid, not_found
from .validation import as_object, body_row, choice, integer, items, query_int, text, url_row

PRODUCT_TYPES = ("raw", "made")


def product_view(row: sqlite3.Row) -> dict[str, Any]:
    return {field: row[field] for field in ("id", "sku", "name", "type", "unit_cost")}


def sku_exists(conn: sqlite3.Connection, sku: str) -> bool:
    found = conn.execute("SELECT 1 FROM products WHERE sku_key = ?", (sku.casefold(),))
    return found.fetchone() is not None


def insert_product(
    conn: sqlite3.Connection, sku: str, name: str, kind: str, unit_cost: int | None
) -> int | None:
    return conn.execute(
        "INSERT INTO products (sku, sku_key, name, type, unit_cost) VALUES (?, ?, ?, ?, ?)",
        (sku, sku.casefold(), name, kind, unit_cost),
    ).lastrowid


@post("/api/products")
def create_product(ctx: Context) -> Any:
    data = ctx.json()
    sku, name = text(data, "sku"), text(data, "name")
    kind = choice(data, "type", PRODUCT_TYPES)
    unit_cost = None
    if kind == "raw":
        unit_cost = integer(data, "unit_cost", 0)
    elif data.get("unit_cost") is not None:
        raise invalid()
    if sku_exists(ctx.conn, sku):
        raise conflict("DUPLICATE_SKU")
    product_id = insert_product(ctx.conn, sku, name, kind, unit_cost)
    return {"id": product_id, "sku": sku, "name": name, "type": kind, "unit_cost": unit_cost}


@get("/api/products")
def list_products(ctx: Context) -> Any:
    return [product_view(row) for row in ctx.conn.execute("SELECT * FROM products ORDER BY id")]


@get("/api/products/{id}")
def get_product(ctx: Context) -> Any:
    return product_view(url_row(ctx.conn, "products", ctx.path["id"]))


def latest_version(conn: sqlite3.Connection, table: str, product_id: int) -> int:
    """Versão mais recente em bom_items ou routing_steps; 0 se não há."""
    row = conn.execute(
        f"SELECT COALESCE(MAX(version), 0) FROM {table} WHERE product_id = ?", (product_id,)
    ).fetchone()
    return int(row[0])


def bom_items(conn: sqlite3.Connection, product_id: int, version: int) -> list[dict[str, int]]:
    rows = conn.execute(
        "SELECT component_id, quantity FROM bom_items"
        " WHERE product_id = ? AND version = ? ORDER BY position",
        (product_id, version),
    )
    return [dict(row) for row in rows]


def latest_bom(conn: sqlite3.Connection, product_id: int) -> list[dict[str, int]]:
    return bom_items(conn, product_id, latest_version(conn, "bom_items", product_id))


def _reaches(conn: sqlite3.Connection, starts: list[int], target: int) -> bool:
    pending, seen = list(starts), set(starts)
    while pending:
        current = pending.pop()
        if current == target:
            return True
        for item in latest_bom(conn, current):
            if item["component_id"] not in seen:
                seen.add(item["component_id"])
                pending.append(item["component_id"])
    return False


@post("/api/products/{id}/bom")
def create_bom(ctx: Context) -> Any:
    conn = ctx.conn
    product = url_row(conn, "products", ctx.path["id"])
    entries = [as_object(item) for item in items(ctx.json(), "items", 1)]
    if product["type"] != "made":
        raise invalid()
    lines = [
        {
            "component_id": int(body_row(conn, "products", item, "component_id")["id"]),
            "quantity": integer(item, "quantity", 1),
        }
        for item in entries
    ]
    components = [line["component_id"] for line in lines]
    if len(set(components)) != len(components):
        raise invalid()
    if _reaches(conn, components, product["id"]):
        raise conflict("BOM_CYCLE")
    version = latest_version(conn, "bom_items", product["id"]) + 1
    conn.executemany(
        "INSERT INTO bom_items VALUES (?, ?, ?, ?, ?)",
        [
            (product["id"], version, position, line["component_id"], line["quantity"])
            for position, line in enumerate(lines, 1)
        ],
    )
    return {"version": version, "items": lines}


@get("/api/products/{id}/bom")
def get_bom(ctx: Context) -> Any:
    product = url_row(ctx.conn, "products", ctx.path["id"])
    if "version" in ctx.query:
        version = query_int(ctx.query, "version")
    else:
        version = latest_version(ctx.conn, "bom_items", product["id"])
    lines = bom_items(ctx.conn, product["id"], version)
    if not lines:
        raise not_found()
    return {"version": version, "items": lines}


@get("/api/products/{id}/explosion")
def explode(ctx: Context) -> Any:
    conn = ctx.conn
    root = url_row(conn, "products", ctx.path["id"])["id"]
    quantity = query_int(ctx.query, "quantity", 1)
    raw = {row["id"] for row in conn.execute("SELECT id FROM products WHERE type = 'raw'")}

    # Pós-ordem iterativa: cada produto é visitado uma vez, mesmo que
    # apareça em vários ramos, e a profundidade não é limitada pela pilha.
    boms: dict[int, list[dict[str, int]]] = {}
    postorder: list[int] = []
    stack = [(root, False)]
    while stack:
        current, expanded = stack.pop()
        if expanded:
            postorder.append(current)
        elif current not in boms:
            boms[current] = [] if current in raw else latest_bom(conn, current)
            if current not in raw and not boms[current]:
                raise conflict("BOM_MISSING")
            stack.append((current, True))
            stack.extend((item["component_id"], False) for item in boms[current])

    needed = dict.fromkeys(postorder, 0)
    needed[root] = quantity
    for current in reversed(postorder):
        for item in boms[current]:
            needed[item["component_id"]] += needed[current] * item["quantity"]
    return {
        "materials": [
            {"product_id": product_id, "quantity": needed[product_id]}
            for product_id in sorted(needed)
            if product_id in raw
        ]
    }
