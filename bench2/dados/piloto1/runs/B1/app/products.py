"""Produtos, estrutura e explosão."""

import sqlite3
from typing import Any

from app.core import validation as v
from app.core.errors import conflict, invalid, not_found
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_TYPES = ("raw", "made")
_SELECT = "SELECT id, sku, name, type, unit_cost FROM products"
# Acima disso o inteiro passa do limite de dígitos que o Python converte em texto.
_MAX_DEMAND_BITS = 14_000


def insert_product(
    conn: sqlite3.Connection, sku: str, name: str, kind: str, unit_cost: int | None
) -> int:
    """Recebe campos já validados; 409 DUPLICATE_SKU."""
    key = sku.casefold()
    if conn.execute("SELECT 1 FROM products WHERE sku_key = ?", (key,)).fetchone():
        raise conflict("DUPLICATE_SKU")
    cursor = conn.execute(
        "INSERT INTO products (sku, sku_key, name, type, unit_cost) VALUES (?, ?, ?, ?, ?)",
        (sku, key, name, kind, unit_cost),
    )
    assert cursor.lastrowid is not None
    return cursor.lastrowid


def get_product(conn: sqlite3.Connection, product_id: int) -> sqlite3.Row:
    row: sqlite3.Row | None = conn.execute(f"{_SELECT} WHERE id = ?", (product_id,)).fetchone()
    if row is None:
        raise not_found()
    return row


def latest_bom_version(conn: sqlite3.Connection, product_id: int) -> int | None:
    row = conn.execute(
        "SELECT MAX(version) FROM bom_versions WHERE product_id = ?", (product_id,)
    ).fetchone()
    version: int | None = row[0]
    return version


def _bom_items(conn: sqlite3.Connection, product_id: int, version: int) -> list[tuple[int, int]]:
    rows = conn.execute(
        "SELECT component_id, quantity FROM bom_items"
        " WHERE product_id = ? AND version = ? ORDER BY position",
        (product_id, version),
    )
    return [(row["component_id"], row["quantity"]) for row in rows]


def _latest_items(conn: sqlite3.Connection, product_id: int) -> list[tuple[int, int]]:
    version = latest_bom_version(conn, product_id)
    return [] if version is None else _bom_items(conn, product_id, version)


def _bom_dict(version: int, items: list[tuple[int, int]]) -> dict[str, Any]:
    return {
        "version": version,
        "items": [{"component_id": item, "quantity": quantity} for item, quantity in items],
    }


def _reaches(conn: sqlite3.Connection, starts: list[int], target: int) -> bool:
    pending = list(starts)
    seen: set[int] = set()
    while pending:
        node = pending.pop()
        if node == target:
            return True
        if node not in seen:
            seen.add(node)
            pending.extend(component for component, _ in _latest_items(conn, node))
    return False


@api.post("/api/products", status=201)
def create_product(ctx: Ctx) -> Any:
    body = ctx.body()
    sku = v.get_text(body, "sku")
    name = v.get_text(body, "name")
    kind = v.get_choice(body, "type", _TYPES)
    unit_cost = None
    if kind == "raw":
        unit_cost = v.get_int(body, "unit_cost", minimum=0)
    elif body.get("unit_cost") is not None:
        raise invalid()
    product_id = insert_product(ctx.conn, sku, name, kind, unit_cost)
    return dict(get_product(ctx.conn, product_id))


@api.get("/api/products")
def list_products(ctx: Ctx) -> Any:
    return [dict(row) for row in ctx.conn.execute(f"{_SELECT} ORDER BY id")]


@api.get("/api/products/{id}")
def show_product(ctx: Ctx) -> Any:
    return dict(get_product(ctx.conn, ctx.path_id("id")))


@api.post("/api/products/{id}/bom", status=201)
def create_bom(ctx: Ctx) -> Any:
    product = get_product(ctx.conn, ctx.path_id("id"))
    items = [
        (v.get_int(item, "component_id"), v.get_int(item, "quantity", minimum=1))
        for item in v.get_list(ctx.body(), "items", min_items=1)
    ]
    components = [component for component, _ in items]
    if product["type"] != "made" or len(set(components)) != len(components):
        raise invalid()
    for component in components:
        if not ctx.conn.execute("SELECT 1 FROM products WHERE id = ?", (component,)).fetchone():
            raise invalid()
    if _reaches(ctx.conn, components, product["id"]):
        raise conflict("BOM_CYCLE")
    version = (latest_bom_version(ctx.conn, product["id"]) or 0) + 1
    ctx.conn.execute("INSERT INTO bom_versions VALUES (?, ?)", (product["id"], version))
    ctx.conn.executemany(
        "INSERT INTO bom_items VALUES (?, ?, ?, ?, ?)",
        [(product["id"], version, position, *item) for position, item in enumerate(items)],
    )
    return _bom_dict(version, items)


@api.get("/api/products/{id}/bom")
def show_bom(ctx: Ctx) -> Any:
    product_id = get_product(ctx.conn, ctx.path_id("id"))["id"]
    version = v.query_int(ctx.query, "version", required=False)
    latest = latest_bom_version(ctx.conn, product_id)
    if version is None:
        version = latest
    if latest is None or version is None or not 1 <= version <= latest:
        raise not_found()
    return _bom_dict(version, _bom_items(ctx.conn, product_id, version))


def _explode(conn: sqlite3.Connection, root: int, quantity: int) -> dict[int, int]:
    """Demanda de cada raw, propagada em ordem topológica."""
    children: dict[int, list[tuple[int, int]]] = {}
    parents = {root: 0}
    raws: set[int] = set()
    pending = [root]
    while pending:
        node = pending.pop()
        if get_product(conn, node)["type"] == "raw":
            raws.add(node)
            children[node] = []
            continue
        children[node] = _latest_items(conn, node)
        if not children[node]:
            raise conflict("BOM_MISSING")
        for component, _ in children[node]:
            if component not in parents:
                parents[component] = 0
                pending.append(component)
            parents[component] += 1

    demand = dict.fromkeys(children, 0)
    demand[root] = quantity
    ready = [root]
    while ready:
        node = ready.pop()
        if demand[node].bit_length() > _MAX_DEMAND_BITS:
            raise invalid()
        for component, each in children[node]:
            demand[component] += demand[node] * each
            parents[component] -= 1
            if parents[component] == 0:
                ready.append(component)
    return {node: demand[node] for node in raws}


@api.get("/api/products/{id}/explosion")
def explosion(ctx: Ctx) -> Any:
    product_id = get_product(ctx.conn, ctx.path_id("id"))["id"]
    quantity = v.query_int(ctx.query, "quantity", minimum=1)
    assert quantity is not None
    materials = _explode(ctx.conn, product_id, quantity)
    return {
        "materials": [
            {"product_id": item, "quantity": total} for item, total in sorted(materials.items())
        ]
    }
