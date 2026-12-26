"""M8: importação de produtos e relatório de ordens em CSV."""

import re
from typing import Any

from fastapi import Response

from .core import Context, get, post
from .errors import ApiError
from .orders import ORDER_STATUSES, order_steps
from .products import PRODUCT_TYPES, insert_product, sku_exists
from .validation import MAX_INT, choice, clean_text

HEADER = ["sku", "name", "type", "unit_cost"]
_BOM = b"\xef\xbb\xbf"
_MONEY = re.compile(r"([0-9]+|[1-9][0-9]{0,2}(?:\.[0-9]{3})+)(?:,([0-9]{2}))?")
_FIELD = re.compile(r'"((?:[^"]|"")*)"|([^";]*)')


def split_line(line: bytes) -> list[str]:
    """Separa os campos de uma linha; ValueError se ela é malformada."""
    text = line.decode("utf-8")
    if "\r" in text:
        raise ValueError("quebra de linha dentro de campo")
    fields: list[str] = []
    position = 0
    while True:
        match = _FIELD.match(text, position)
        assert match is not None  # a segunda alternativa aceita vazio
        quoted, plain = match.groups()
        fields.append(plain if quoted is None else quoted.replace('""', '"'))
        position = match.end()
        if position == len(text):
            return fields
        if text[position] != ";":
            raise ValueError("aspas fora do padrão")
        position += 1


def parse_money(text: str) -> int:
    """Converte reais no formato brasileiro para centavos."""
    match = _MONEY.fullmatch(text)
    if match is None or len(text) > 30:
        raise ValueError("valor inválido")
    cents = int(match[1].replace(".", "")) * 100 + int(match[2] or 0)
    if cents > MAX_INT:
        raise ValueError("valor grande demais")
    return cents


def _parse_product(fields: list[str]) -> tuple[str, str, str, int | None]:
    """Valida os campos; ValueError ou ApiError se algum é inválido."""
    if len(fields) != len(HEADER):
        raise ValueError("número de colunas")
    sku, name, kind, cost = fields
    if kind not in PRODUCT_TYPES or (kind == "made" and cost):
        raise ValueError("tipo ou custo")
    unit_cost = parse_money(cost) if kind == "raw" else None
    return clean_text(sku), clean_text(name), kind, unit_cost


@post("/api/import/products")
def import_products(ctx: Context) -> Any:
    lines = [line.removesuffix(b"\r") for line in ctx.body.removeprefix(_BOM).split(b"\n")]
    errors: list[dict[str, Any]] = []
    products: list[tuple[str, str, str, int | None]] = []
    try:
        header_ok = split_line(lines[0]) == HEADER
    except ValueError:
        header_ok = False
    if not header_ok:
        errors.append({"line": 1, "code": "INVALID_FIELD"})
        lines = []

    seen: set[str] = set()
    for number, line in enumerate(lines[1:], 2):
        if not line:
            continue
        key = ""
        try:
            fields = split_line(line)
            key = fields[0].strip().casefold()
            product = _parse_product(fields)
        except (ValueError, ApiError):
            errors.append({"line": number, "code": "INVALID_FIELD"})
        else:
            if key in seen or sku_exists(ctx.conn, product[0]):
                errors.append({"line": number, "code": "DUPLICATE_SKU"})
            products.append(product)
        # Um sku conta como já presente mesmo que a linha dele tenha erro.
        seen.add(key)
    if errors:
        raise ApiError(422, "INVALID_CSV", lines=errors)
    for product in products:
        insert_product(ctx.conn, *product)
    return {"imported": len(products)}


def _csv_field(value: Any) -> str:
    text = str(value)
    if any(char in text for char in ';"\r\n'):
        return '"' + text.replace('"', '""') + '"'
    return text


@get("/api/reports/orders.csv")
def orders_report(ctx: Context) -> Any:
    wanted = choice(ctx.query, "status", ORDER_STATUSES) if "status" in ctx.query else None
    rows: list[list[Any]] = [["id", "sku", "quantity", "status", "good", "scrap", "due"]]
    orders = ctx.conn.execute(
        "SELECT o.*, p.sku FROM orders o JOIN products p ON p.id = o.product_id ORDER BY o.id"
    ).fetchall()
    for order in orders:
        if wanted not in (None, order["status"]):
            continue
        steps = order_steps(ctx.conn, order)
        sku = order["sku"]
        if sku.startswith(("=", "+", "-", "@")):
            sku = "'" + sku
        rows.append(
            [
                order["id"],
                sku,
                order["quantity"],
                order["status"],
                steps[-1].good,
                sum(step.scrap for step in steps),
                order["due"],
            ]
        )
    content = "".join(";".join(map(_csv_field, row)) + "\n" for row in rows)
    return Response(content, media_type="text/csv; charset=utf-8")
