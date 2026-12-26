"""Importação de produtos por CSV."""

import re
from typing import Any

from app.core.errors import ApiError
from app.core.web import ApiRouter, Ctx
from app.products import insert_product

api = ApiRouter()

_HEADER = b"sku;name;type;unit_cost"
_BOM = b"\xef\xbb\xbf"
# Um campo (entre aspas ou sem aspas) seguido do separador ou do fim da linha.
_FIELD = re.compile(r'("[^"]*(?:""[^"]*)*"|[^";]*)(;|\Z)')
_MONEY = re.compile(r"([0-9]+|[1-9][0-9]{0,2}(?:\.[0-9]{3})+)(?:,([0-9]{2}))?")
_MAX_CENTS = 2**63 - 1

Product = tuple[str, str, str, int | None]


def _split(line: bytes) -> list[str] | None:
    """Colunas da linha, ou None se não for CSV estrito em UTF-8."""
    try:
        text = line.decode("utf-8")
    except UnicodeDecodeError:
        return None
    fields: list[str] = []
    position = 0
    while match := _FIELD.match(text, position):
        value, separator = match.groups()
        if value.startswith('"'):
            value = value[1:-1].replace('""', '"')
        fields.append(value)
        if not separator:
            return fields
        position = match.end()
    return None


def _cents(text: str) -> int | None:
    match = _MONEY.fullmatch(text)
    if match is None:
        return None
    digits = (match[1].replace(".", "") + (match[2] or "00")).lstrip("0") or "0"
    if len(digits) > len(str(_MAX_CENTS)) or int(digits) > _MAX_CENTS:
        return None
    return int(digits)


def _product(sku: str, name: str, kind: str, cost: str) -> Product | None:
    if not sku or not name:
        return None
    if kind == "made" and not cost:
        return sku, name, kind, None
    cents = _cents(cost)
    if kind == "raw" and cents is not None:
        return sku, name, kind, cents
    return None


@api.post("/api/import/products", status=201)
def import_products(ctx: Ctx) -> Any:
    lines = [line.removesuffix(b"\r") for line in ctx.raw.removeprefix(_BOM).split(b"\n")]
    products: list[Product] = []
    errors: list[dict[str, Any]] = []
    seen: set[str] = set()
    if lines[0] != _HEADER:
        errors.append({"line": 1, "code": "INVALID_FIELD"})
        lines = []
    for number, line in enumerate(lines[1:], start=2):
        if not line:
            continue
        fields = _split(line)
        if fields is None or len(fields) != 4:
            errors.append({"line": number, "code": "INVALID_FIELD"})
            continue
        sku, name = fields[0].strip(), fields[1].strip()
        key = sku.casefold()
        duplicate = key in seen or bool(
            ctx.conn.execute("SELECT 1 FROM products WHERE sku_key = ?", (key,)).fetchone()
        )
        if sku:
            seen.add(key)
        product = _product(sku, name, fields[2], fields[3])
        if product is None:
            errors.append({"line": number, "code": "INVALID_FIELD"})
        elif duplicate:
            errors.append({"line": number, "code": "DUPLICATE_SKU"})
        else:
            products.append(product)
    if errors:
        raise ApiError(422, "INVALID_CSV", {"lines": errors})
    for product in products:
        insert_product(ctx.conn, *product)
    return {"imported": len(products)}
