"""M8: importação de produtos e relatório de ordens em CSV."""

import csv
import io
import re
from typing import Any

from fastapi import Response

from app.errors import ApiError, invalid
from app.http import Req, Router
from app.orders import STATUSES, order_steps
from app.products import TYPES, insert_product, sku_exists, sku_key
from app.validation import MAX_INT, as_choice, as_text

router = Router()

HEADER = "sku;name;type;unit_cost"
_FIELD = re.compile(r'"((?:[^"]|"")*)"|([^";]*)')
_MONEY = re.compile(r"([1-9][0-9]{0,2}(?:\.[0-9]{3})+|[0-9]+)(?:,([0-9]{2}))?")


def _split(line: str) -> list[str]:
    """Separa os campos conforme a RFC 4180; o módulo csv aceita aspas malformadas."""
    fields: list[str] = []
    position = 0
    while True:
        match = _FIELD.match(line, position)
        assert match is not None  # o campo vazio sempre casa
        quoted = match[1]
        fields.append(match[2] if quoted is None else quoted.replace('""', '"'))
        position = match.end()
        if position == len(line):
            return fields
        if line[position] != ";":
            raise invalid()
        position += 1


def _parse_money(text: str) -> int:
    match = _MONEY.fullmatch(text)
    if match is None or len(text) > 30:
        raise invalid()
    cents = int(match[1].replace(".", "")) * 100 + int(match[2] or 0)
    if cents > MAX_INT:
        raise invalid()
    return cents


@router.post("/api/import/products", raw_body=True)
def import_products(req: Req) -> Any:
    lines = req.raw.removeprefix(b"\xef\xbb\xbf").split(b"\n")
    lines = [line.removesuffix(b"\r") for line in lines]
    if lines[0] != HEADER.encode():
        raise _invalid_csv([{"line": 1, "code": "INVALID_FIELD"}])

    errors: list[dict[str, Any]] = []
    seen: set[str] = set()
    imported = 0
    for number, line in enumerate(lines[1:], 2):
        if not line:
            continue
        try:
            fields = _split(line.decode("utf-8"))
            if len(fields) != 4:
                raise invalid()
            sku = as_text(fields[0])
            repeated = sku_key(sku) in seen
            seen.add(sku_key(sku))  # conta mesmo que o resto da linha seja inválido
            name = as_text(fields[1])
            kind = as_choice(fields[2], TYPES)
            if kind == "made" and fields[3]:
                raise invalid()
            unit_cost = _parse_money(fields[3]) if kind == "raw" else None
        except (ApiError, UnicodeDecodeError):
            errors.append({"line": number, "code": "INVALID_FIELD"})
            continue
        if repeated or sku_exists(req.db, sku):
            errors.append({"line": number, "code": "DUPLICATE_SKU"})
            continue
        insert_product(req.db, sku, name, kind, unit_cost)
        imported += 1
    if errors:
        raise _invalid_csv(errors)  # a transação desfaz as linhas já inseridas
    return {"imported": imported}


def _invalid_csv(lines: list[dict[str, Any]]) -> ApiError:
    return ApiError(422, "INVALID_CSV", lines=lines)


@router.get("/api/reports/orders.csv")
def orders_report(req: Req) -> Any:
    status = req.query.get("status")
    if status is not None:
        as_choice(status, STATUSES)
    orders = req.db.execute(
        "SELECT o.*, p.sku FROM orders o JOIN products p ON p.id = o.product_id"
        " WHERE ? IS NULL OR o.status = ? ORDER BY o.id",
        (status, status),
    ).fetchall()
    output = io.StringIO()
    writer = csv.writer(output, delimiter=";", lineterminator="\n")
    writer.writerow(["id", "sku", "quantity", "status", "good", "scrap", "due"])
    for order in orders:
        steps = order_steps(req.db, order)
        sku = order["sku"]
        writer.writerow(
            [
                order["id"],
                f"'{sku}" if sku.startswith(("=", "+", "-", "@")) else sku,
                order["quantity"],
                order["status"],
                steps[-1].good,
                sum(step.scrap for step in steps),
                order["due"],
            ]
        )
    return Response(output.getvalue(), media_type="text/csv")
