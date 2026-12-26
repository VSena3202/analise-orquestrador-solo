"""M1: produtos, estrutura (BOM) e explosão. Inclui o roteiro de M3."""

import sqlite3
from typing import Any

from app.errors import conflict, invalid, not_found
from app.http import Req, Router
from app.validation import as_choice, as_int, as_list, as_object, as_text, query_int

router = Router()

TYPES = ("raw", "made")


def sku_key(sku: str) -> str:
    return sku.casefold()


def find_product(db: sqlite3.Connection, product_id: int) -> sqlite3.Row | None:
    row: sqlite3.Row | None = db.execute(
        "SELECT id, sku, name, type, unit_cost FROM products WHERE id = ?", (product_id,)
    ).fetchone()
    return row


def product_in_url(req: Req) -> sqlite3.Row:
    product = find_product(req.db, req.path_int("id"))
    if product is None:
        raise not_found()
    return product


def product_in_body(db: sqlite3.Connection, value: Any) -> sqlite3.Row:
    product = find_product(db, as_int(value))
    if product is None:
        raise invalid()
    return product


def sku_exists(db: sqlite3.Connection, sku: str) -> bool:
    found = db.execute("SELECT 1 FROM products WHERE sku_key = ?", (sku_key(sku),)).fetchone()
    return found is not None


def insert_product(
    db: sqlite3.Connection, sku: str, name: str, kind: str, unit_cost: int | None
) -> int | None:
    return db.execute(
        "INSERT INTO products (sku, sku_key, name, type, unit_cost) VALUES (?, ?, ?, ?, ?)",
        (sku, sku_key(sku), name, kind, unit_cost),
    ).lastrowid


def latest_version(db: sqlite3.Connection, table: str, product_id: int) -> int:
    """Versão mais recente em bom_items ou routing_steps; 0 se não houver."""
    row = db.execute(f"SELECT MAX(version) FROM {table} WHERE product_id = ?", (product_id,))
    return row.fetchone()[0] or 0


def bom_items(db: sqlite3.Connection, product_id: int, version: int) -> list[dict[str, int]]:
    rows = db.execute(
        "SELECT component_id, quantity FROM bom_items WHERE product_id = ? AND version = ?"
        " ORDER BY position",
        (product_id, version),
    )
    return [dict(row) for row in rows]


def latest_bom(db: sqlite3.Connection, product_id: int) -> list[dict[str, int]]:
    return bom_items(db, product_id, latest_version(db, "bom_items", product_id))


@router.post("/api/products")
def create_product(req: Req) -> Any:
    body = req.body
    sku = as_text(body.get("sku"))
    name = as_text(body.get("name"))
    kind = as_choice(body.get("type"), TYPES)
    unit_cost = body.get("unit_cost")
    if kind == "raw":
        as_int(unit_cost, 0)
    elif unit_cost is not None:
        raise invalid()
    if sku_exists(req.db, sku):
        raise conflict("DUPLICATE_SKU")
    product_id = insert_product(req.db, sku, name, kind, unit_cost)
    return {"id": product_id, "sku": sku, "name": name, "type": kind, "unit_cost": unit_cost}


@router.get("/api/products")
def list_products(req: Req) -> Any:
    rows = req.db.execute("SELECT id, sku, name, type, unit_cost FROM products ORDER BY id")
    return [dict(row) for row in rows]


@router.get("/api/products/{id}")
def get_product(req: Req) -> Any:
    return dict(product_in_url(req))


def _reaches(db: sqlite3.Connection, origins: list[int], target: int) -> bool:
    pending, seen = list(origins), set(origins)
    while pending:
        current = pending.pop()
        if current == target:
            return True
        for item in latest_bom(db, current):
            if item["component_id"] not in seen:
                seen.add(item["component_id"])
                pending.append(item["component_id"])
    return False


@router.post("/api/products/{id}/bom")
def create_bom(req: Req) -> Any:
    db, product = req.db, product_in_url(req)
    if product["type"] != "made":
        raise invalid()
    items: list[dict[str, int]] = []
    for value in as_list(req.body.get("items")):
        item = as_object(value)
        component = product_in_body(db, item.get("component_id"))
        items.append({"component_id": component["id"], "quantity": as_int(item.get("quantity"))})
    components = [item["component_id"] for item in items]
    if len(set(components)) != len(components):
        raise invalid()
    if _reaches(db, components, product["id"]):
        raise conflict("BOM_CYCLE")
    version = latest_version(db, "bom_items", product["id"]) + 1
    db.executemany(
        "INSERT INTO bom_items VALUES (?, ?, ?, ?, ?)",
        [
            (product["id"], version, position, item["component_id"], item["quantity"])
            for position, item in enumerate(items, 1)
        ],
    )
    return {"version": version, "items": items}


@router.get("/api/products/{id}/bom")
def get_bom(req: Req) -> Any:
    product = product_in_url(req)
    if "version" in req.query:
        # Um número menor que 1 é uma versão que não existe: 404, não 422.
        version = query_int(req.query["version"], low=-(10**19))
    else:
        version = latest_version(req.db, "bom_items", product["id"])
    items = bom_items(req.db, product["id"], version) if version > 0 else []
    if not items:
        raise not_found()
    return {"version": version, "items": items}


@router.get("/api/products/{id}/explosion")
def explode(req: Req) -> Any:
    db, root = req.db, product_in_url(req)
    quantity = query_int(req.query.get("quantity"))

    # Pós-ordem iterativa: ao inverter, todo pai vem antes dos seus componentes.
    boms: dict[int, list[dict[str, int]]] = {}
    raws: set[int] = set()
    postorder: list[int] = []
    stack = [(root["id"], False)]
    while stack:
        product_id, expanded = stack.pop()
        if expanded:
            postorder.append(product_id)
            continue
        if product_id in boms:
            continue
        product = root if product_id == root["id"] else find_product(db, product_id)
        assert product is not None
        boms[product_id] = latest_bom(db, product_id)
        if product["type"] == "raw":
            raws.add(product_id)
        elif not boms[product_id]:
            raise conflict("BOM_MISSING")
        stack.append((product_id, True))
        stack.extend((item["component_id"], False) for item in boms[product_id])

    needed = dict.fromkeys(postorder, 0)
    needed[root["id"]] = quantity
    for product_id in reversed(postorder):
        for item in boms[product_id]:
            needed[item["component_id"]] += needed[product_id] * item["quantity"]
    return {
        "materials": [{"product_id": raw, "quantity": needed[raw]} for raw in sorted(raws)]
    }


@router.post("/api/products/{id}/routing")
def create_routing(req: Req) -> Any:
    db, product = req.db, product_in_url(req)
    if product["type"] != "made":
        raise invalid()
    steps: list[dict[str, int]] = []
    for seq, value in enumerate(as_list(req.body.get("steps")), 1):
        step = as_object(value)
        machine_id = as_int(step.get("machine_id"))
        if db.execute("SELECT 1 FROM machines WHERE id = ?", (machine_id,)).fetchone() is None:
            raise invalid()
        steps.append(
            {
                "seq": seq,
                "machine_id": machine_id,
                "setup_minutes": as_int(step.get("setup_minutes"), 0),
                "minutes_per_unit": as_int(step.get("minutes_per_unit")),
            }
        )
    version = latest_version(db, "routing_steps", product["id"]) + 1
    db.executemany(
        "INSERT INTO routing_steps VALUES (?, ?, ?, ?, ?, ?)",
        [(product["id"], version, *step.values()) for step in steps],
    )
    return {"version": version, "steps": steps}
