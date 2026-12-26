"""Relatórios."""

from typing import Any

from fastapi import Response

from app.core.errors import invalid
from app.core.web import ApiRouter, Ctx

api = ApiRouter()

_STATUSES = ("draft", "released", "in_progress", "done", "cancelled")
_HEADER = "id;sku;quantity;status;good;scrap;due"
_QUERY = """
SELECT o.id, p.sku, o.quantity, o.status,
       COALESCE(SUM(CASE WHEN s.seq = last.seq THEN s.good END), 0) AS good,
       COALESCE(SUM(s.scrap), 0) AS scrap,
       o.due
FROM orders o
JOIN products p ON p.id = o.product_id
JOIN (SELECT product_id, version, MAX(seq) AS seq
      FROM routing_steps GROUP BY product_id, version) AS last
  ON last.product_id = o.product_id AND last.version = o.routing_version
LEFT JOIN sessions s ON s.order_id = o.id AND s.status = 'finished'
WHERE ?1 IS NULL OR o.status = ?1
GROUP BY o.id
ORDER BY o.id
"""


def _field(value: object) -> str:
    text = str(value)
    if any(char in text for char in ';"\r\n'):
        return '"' + text.replace('"', '""') + '"'
    return text


@api.get("/api/reports/orders.csv")
def orders_csv(ctx: Ctx) -> Any:
    status = ctx.query.get("status")
    if status is not None and status not in _STATUSES:
        raise invalid()
    lines = [_HEADER]
    for row in ctx.conn.execute(_QUERY, (status,)):
        values = dict(row)
        if values["sku"].startswith(("=", "+", "-", "@")):
            values["sku"] = "'" + values["sku"]
        lines.append(";".join(_field(value) for value in values.values()))
    content = "".join(line + "\n" for line in lines)
    return Response(content.encode("utf-8"), media_type="text/csv")
