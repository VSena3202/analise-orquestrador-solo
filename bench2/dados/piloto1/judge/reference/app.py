import csv
import io
import json
import os
import re
import sqlite3
from datetime import datetime, timedelta
from fractions import Fraction as F

from fastapi import FastAPI, Request
from fastapi.responses import JSONResponse, Response

app = FastAPI()
minute = timedelta(minutes=1)


def dt(x):
    assert re.fullmatch(r"\d{4}-\d\d-\d\dT\d\d:\d\d", x)
    return datetime.fromisoformat(x)


def fmt(x):
    return x.isoformat(timespec="minutes")


def num(x, lo=1):
    assert type(x) is int and x >= lo
    return x


def txt(x):
    assert isinstance(x, str) and x.strip()
    return x.strip()


def need(cond, code):
    if not cond:
        raise RuntimeError(code)


def find(rows, key):
    if not str(key).isdigit() or not 1 <= int(key) <= len(rows):
        raise LookupError
    return rows[int(key) - 1]


def valid(rows, key):
    return rows[num(key) - 1]


def rounded(x, n=0):
    v = (2 * x * 10**n + 1) // 2
    return v / 10**n if n else v


def writer(rows):
    buf = io.StringIO()
    csv.writer(buf, delimiter=";", lineterminator="\n").writerows(rows)
    return buf.getvalue()


def shift(m, t):
    k = t.weekday() * 1440 + t.hour * 60 + t.minute
    return any((k - a) % 10080 < b - a for a, b in windows(m))


def windows(m):
    def mins(s):
        assert re.fullmatch(r"([01]\d|2[0-3]):[0-5]\d", s)
        return int(s[:2]) * 60 + int(s[3:])

    for r in m["shifts"]:
        d = num(r["weekday"], 0)
        assert d < 7
        a, b = mins(r["start"]), mins(r["end"])
        assert a != b
        yield d * 1440 + a, d * 1440 + a + (b - a) % 1440


@app.api_route("/api/{path:path}", methods=["GET", "POST"])
async def handle(path: str, req: Request):
    raw = await req.body()
    db = sqlite3.connect(os.environ["DB_PATH"])
    try:
        db.execute("create table if not exists state(s text)")
        db.execute("begin immediate")
        row = db.execute("select s from state").fetchone()
        s: dict = (
            json.loads(row[0])
            if row
            else {k: [] for k in "plmos"}
            | {k: {} for k in ["bom", "route", "serial", "cache", "use", "times", "inspection"]}
        )
        key = req.headers.get("Idempotency-Key") if req.method == "POST" else None
        body = (
            raw.decode("utf-8-sig") if path == "import/products" else json.loads(raw or b"{}")
        )
        if key is not None and key in s["cache"]:
            old, data, status, out = s["cache"][key]
            need(old == path and data == body, "IDEMPOTENCY_CONFLICT")
        else:
            status, out = dispatch(s, path, body, dict(req.query_params), req.method == "POST")
            if status >= 400:
                return JSONResponse(out, status)
            if key is not None and status < 300:
                s["cache"][key] = [path, body, status, out]
            db.execute("delete from state")
            db.execute("insert into state values (?)", (json.dumps(s),))
            db.commit()
        return (
            Response(out, media_type="text/csv")
            if isinstance(out, str)
            else JSONResponse(out, status)
        )
    except RuntimeError as e:
        return JSONResponse({"error": str(e)}, 409)
    except (ValueError, TypeError, AssertionError, IndexError, KeyError, AttributeError):
        return JSONResponse({"error": "INVALID"}, 422)
    except LookupError:
        return JSONResponse({"error": "NOT_FOUND"}, 404)
    finally:
        db.close()


def dispatch(s, path, b, q, post):
    P, L, M, Orders, S = [s[k] for k in "plmos"]
    B, R, Z, U, T = [s[k] for k in ["bom", "route", "serial", "use", "times"]]
    parts = path.split("/") + [""] * 5
    kind, i, op, seq = parts[:4]

    def add(rows, obj):
        obj["id"] = len(rows) + 1
        rows.append(obj)
        return 201, obj

    def product(d):
        typ = d["type"]
        assert typ in ("made", "raw")
        cost = d.get("unit_cost")
        if typ == "raw":
            num(cost, 0)
        else:
            assert cost is None
        return dict(type=typ, name=txt(d["name"]), sku=txt(d["sku"]), unit_cost=cost)

    def dup(sku):
        return any(p["sku"].casefold() == sku.casefold() for p in P)

    def lots(pid):
        return sorted(
            [batch for batch in L if batch["product_id"] == pid],
            key=lambda batch: (T[str(batch["lot_id"])], batch["lot_id"]),
        )

    def lot(pid, name, n, at, cost, blocked):
        dt(at)
        need(all(batch["lot"] != name for batch in lots(pid)), "DUPLICATE_LOT")
        batch = dict(
            lot_id=len(L) + 1,
            product_id=pid,
            lot=name,
            on_hand=n,
            reserved=0,
            blocked=blocked,
            unit_cost=cost,
        )
        L.append(batch)
        T[str(len(L))] = at
        return 201, batch

    if path == "products":
        if not post:
            return 200, P
        p = product(b)
        need(not dup(p["sku"]), "DUPLICATE_SKU")
        return add(P, p)
    if kind == "products":
        p = find(P, i)
        if not op:
            return 200, p
        versions = B.setdefault(i, [])
        if op == "bom" and not post:
            return 200, find(versions, q.get("version", len(versions)))
        totals: dict[int, int] = {}

        def walk(pid, n, seen):
            need(pid not in seen, "BOM_CYCLE")
            if find(P, pid)["type"] == "raw":
                totals[pid] = totals.get(pid, 0) + n
            elif B.get(str(pid)):
                for c in B[str(pid)][-1]["items"]:
                    walk(c["component_id"], n * c["quantity"], seen | {pid})
            else:
                need(op != "explosion", "BOM_MISSING")

        if op == "explosion":
            walk(p["id"], num(int(q["quantity"])), set())
            return 200, dict(
                materials=[dict(product_id=k, quantity=v) for k, v in sorted(totals.items())]
            )
        assert p["type"] == "made"
        if op == "bom":
            items = b["items"]
            assert items and len({x["component_id"] for x in items}) == len(items)
            for x in items:
                valid(P, x["component_id"])
                num(x["quantity"])
            versions.append(dict(version=len(versions) + 1, items=items))
            walk(p["id"], 1, set())
        else:
            versions = R.setdefault(i, [])
            assert b["steps"]
            for j, x in enumerate(b["steps"], 1):
                valid(M, x["machine_id"])
                num(x["setup_minutes"], 0)
                num(x["minutes_per_unit"])
                x["seq"] = j
            versions.append(dict(version=len(versions) + 1, steps=b["steps"]))
        return 201, versions[-1]
    if path == "stock/receipts":
        p = valid(P, b["product_id"])
        assert p["type"] == "raw"
        return lot(
            p["id"],
            txt(b["lot"]),
            num(b["quantity"]),
            b["at"],
            num(b.get("unit_cost", p["unit_cost"]), 0),
            False,
        )
    if path == "stock/adjustments":
        batch = valid(L, b["lot_id"])
        txt(b["reason"])
        assert type(b["delta"]) is int and b["delta"]
        batch["on_hand"] += b["delta"]
        need(batch["on_hand"] >= batch["reserved"], "INSUFFICIENT_STOCK")
        return 201, batch
    if kind == "stock":
        pid = find(P, i)["id"]
        ls = lots(pid)
        return 200, dict(
            product_id=pid,
            lots=ls,
            on_hand=sum(batch["on_hand"] for batch in ls),
            reserved=sum(batch["reserved"] for batch in ls),
            available=sum(
                batch["on_hand"] - batch["reserved"] for batch in ls if not batch["blocked"]
            ),
        )

    def approved(batch):
        return all(
            z["status"] == "approved" for z in Z.values() if z["lot_id"] == batch["lot_id"]
        )

    if kind == "lots" and op != "where-used":
        batch = find(L, i)
        if op == "block":
            need(not batch["reserved"], "LOT_RESERVED")
        else:
            need(approved(batch), "QUALITY_PENDING")
        batch["blocked"] = op == "block"
        return 200, batch
    if path == "machines":
        m = dict(name=txt(b["name"]), hourly_rate=num(b["hourly_rate"], 0), shifts=b["shifts"])
        used: set[int] = set()
        for a, end in windows(m):
            for n in range(a, end):
                assert n % 10080 not in used
                used.add(n % 10080)
        return add(M, m)
    if path == "orders":
        if not post:
            return 200, Orders
        p = valid(P, b["product_id"])
        k = str(p["id"])
        assert p["type"] == "made" and num(b["priority"]) <= 5
        dt(b["due"])
        num(b["quantity"])
        need(B.get(k), "BOM_MISSING")
        need(R.get(k), "ROUTING_MISSING")
        return add(
            Orders,
            dict(
                **b,
                status="draft",
                bom_version=len(B[k]),
                routing_version=len(R[k]),
                good=0,
                scrap=0,
                reservations=[],
                steps=[dict(**x, status="pending", good=0, scrap=0) for x in R[k][-1]["steps"]],
            ),
        )

    def cost(o):
        need(o["status"] == "done", "INVALID_STATE")
        mat = sum(r["quantity"] * find(L, r["lot_id"])["unit_cost"] for r in U[str(o["id"])])
        machine = rounded(
            F(
                sum(
                    x["worked_minutes"]
                    * find(M, o["steps"][x["seq"] - 1]["machine_id"])["hourly_rate"]
                    for x in S
                    if x["order_id"] == o["id"] and x["status"] == "finished"
                ),
                60,
            )
        )
        return dict(
            material_cost=mat,
            machine_cost=machine,
            total_cost=mat + machine,
            unit_cost=rounded(F(mat + machine, o["good"])) if o["good"] else None,
        )

    def opened(x):
        return x["status"] in ("running", "paused")

    def step(x):
        return find(Orders, x["order_id"])["steps"][x["seq"] - 1]

    def count(st):
        return st["good"] + st["scrap"]

    def capacity(o, n):
        return o["quantity"] if n == 1 else o["steps"][n - 2]["good"]

    if kind == "orders":
        o = find(Orders, i)
        if not op:
            return 200, o
        if op == "cost":
            return 200, cost(o)
        rs = o["reservations"]
        if op == "release":
            need(o["status"] == "draft", "INVALID_STATE")
            for c in sorted(
                B[str(o["product_id"])][o["bom_version"] - 1]["items"],
                key=lambda c: c["component_id"],
            ):
                remaining = c["quantity"] * o["quantity"]
                for batch in lots(c["component_id"]):
                    take = min(remaining, batch["on_hand"] - batch["reserved"])
                    if take and not batch["blocked"]:
                        rs.append(
                            dict(
                                product_id=batch["product_id"],
                                lot_id=batch["lot_id"],
                                quantity=take,
                            )
                        )
                        batch["reserved"] += take
                        remaining -= take
                need(not remaining, "INSUFFICIENT_STOCK")
            o["status"] = "released"
            return 200, o
        if op == "cancel":
            need(o["status"] in ("draft", "released"), "INVALID_STATE")
        else:
            st = find(o["steps"], seq)
            name = txt(b["operator"])
            dt(b["at"])
            rw = b.get("rework", False)
            assert type(rw) is bool
            need(
                o["status"] in ("released", "in_progress") and (rw or st["status"] != "done"),
                "INVALID_STATE",
            )
            active = [x for x in S if opened(x)]
            need(
                all(x["operator"].casefold() != name.casefold() for x in active),
                "OPERATOR_BUSY",
            )
            need(all(step(x)["machine_id"] != st["machine_id"] for x in active), "MACHINE_BUSY")
            need(count(st) > 0 if rw else count(st) < capacity(o, int(seq)), "STEP_NOT_READY")
        for r in rs:
            batch = find(L, r["lot_id"])
            batch["reserved"] -= r["quantity"]
            if op != "cancel":
                batch["on_hand"] -= r["quantity"]
        o["reservations"] = []
        if op == "cancel":
            o["status"] = "cancelled"
            return 200, o
        if o["status"] == "released":
            U[i] = rs
        o["status"] = "in_progress"
        if st["status"] != "done":
            st["status"] = "in_progress"
        s.setdefault("events", {})[str(len(S) + 1)] = [b["at"]]
        return add(
            S,
            dict(
                order_id=o["id"],
                seq=int(seq),
                operator=name,
                rework=rw,
                status="running",
                started_at=b["at"],
                finished_at=None,
                worked_minutes=None,
                good=None,
                scrap=None,
            ),
        )

    def spans(x):
        ev = s["events"][str(x["id"])]
        return [(dt(a), dt(z)) for a, z in zip(ev[::2], ev[1::2], strict=False)]

    if kind == "sessions":
        x = find(S, i)
        o = find(Orders, x["order_id"])
        steps = o["steps"]
        n = x["seq"]
        st = step(x)
        if op == "reverse":
            txt(b["reason"])
            need(x["status"] == "finished" and o["status"] == "in_progress", "INVALID_STATE")
            if n < len(steps):
                need(
                    not any(
                        opened(y) and step(y) == steps[n] and y["order_id"] == o["id"]
                        for y in S
                    )
                    and st["good"] - x["good"] >= count(steps[n]),
                    "REVERSAL_BLOCKED",
                )
            x["status"] = "reversed"
        else:
            ev = s["events"][i]
            assert dt(b["at"]) >= dt(ev[-1])
            ev.append(b["at"])
            if op in ("pause", "resume"):
                if op == "pause":
                    txt(b["reason"])
                need(x["status"] == ("running" if op == "pause" else "paused"), "INVALID_STATE")
                x["status"] = "paused" if op == "pause" else "running"
                return 200, x
            total = num(b["good"], 0) + num(b["scrap"], 0)
            assert not x["rework"] or not total
            need(opened(x), "INVALID_STATE")
            need(total + count(st) <= capacity(o, n), "QUANTITY_EXCEEDED")
            x.update(
                status="finished",
                finished_at=b["at"],
                good=b["good"],
                scrap=b["scrap"],
                worked_minutes=sum((z - a) // minute for a, z in spans(x)),
            )
        done = True
        for j, y in enumerate(steps, 1):
            xs = [
                v
                for v in S
                if v["order_id"] == o["id"] and v["seq"] == j and v["status"] != "reversed"
            ]
            for field in ("good", "scrap"):
                y[field] = sum(v[field] or 0 for v in xs)
            done = done and count(y) == capacity(o, j)
            y["status"] = "done" if done else ("in_progress" if xs else "pending")
        o.update(good=steps[-1]["good"], scrap=sum(y["scrap"] for y in steps))
        if done and not any(opened(v) and v["order_id"] == o["id"] for v in S):
            o["status"] = "done"
            if o["good"]:
                code = f"OP-{o['id']}"
                _, batch = lot(
                    o["product_id"], code, o["good"], b["at"], cost(o)["unit_cost"], True
                )
                for j in range(1, o["good"] + 1):
                    sn = f"{code}-{j:04}"
                    Z[sn] = dict(
                        serial=sn,
                        product_id=o["product_id"],
                        order_id=o["id"],
                        lot_id=batch["lot_id"],
                        status="pending",
                        inspections=[],
                    )
        return 200, x
    if kind == "schedule":
        start = dt(b["from"])
        ids = b["order_ids"]
        assert ids and len(ids) == len(set(ids))
        orders = [valid(Orders, k) for k in ids]
        ends: dict[int, datetime] = {}
        operations = []
        late = []
        for o in sorted(orders, key=lambda o: (o["priority"], o["due"], o["id"])):
            need(o["status"] in ("draft", "released"), "INVALID_STATE")
            t = start
            for st in o["steps"]:
                mid = st["machine_id"]
                m = find(M, mid)
                need(m["shifts"], "NO_CAPACITY")
                t = max(t, ends.get(mid, t))
                segments: list[dict[str, str]] = []
                remaining = st["setup_minutes"] + st["minutes_per_unit"] * o["quantity"]
                while remaining:
                    if shift(m, t):
                        if not segments or segments[-1]["end"] != fmt(t):
                            segments.append(dict(start=fmt(t)))
                        segments[-1]["end"] = fmt(t + minute)
                        remaining -= 1
                    t += minute
                ends[mid] = t
                operations.append(
                    dict(
                        order_id=o["id"],
                        seq=st["seq"],
                        machine_id=mid,
                        start=segments[0]["start"],
                        end=fmt(t),
                        segments=segments,
                    )
                )
            if t > dt(o["due"]):
                late.append(dict(order_id=o["id"], minutes_late=(t - dt(o["due"])) // minute))
        return 200, dict(operations=operations, late=sorted(late, key=lambda x: x["order_id"]))
    if kind == "machines":
        m = find(M, i)
        a, z = dt(q["from"]), dt(q["to"])
        assert a < z
        planned = sum(shift(m, a + j * minute) for j in range((z - a) // minute))
        work = rwmin = good = scrap = ideal = 0
        for x in S:
            if x["status"] != "finished" or step(x)["machine_id"] != m["id"]:
                continue
            w = sum(max(0, (min(end, z) - max(begin, a)) // minute) for begin, end in spans(x))
            work += w
            if x["rework"]:
                rwmin += w
            if a <= dt(x["finished_at"]) < z:
                good += x["good"]
                scrap += x["scrap"]
                ideal += count(x) * step(x)["minutes_per_unit"]
        factors = [
            F(u, v) if v else None
            for u, v in [(work, planned), (ideal, work - rwmin), (good, good + scrap)]
        ]
        av, perf, qual = factors
        factors.append(av * perf * qual if None not in factors else None)
        return 200, dict(
            planned_minutes=planned,
            worked_minutes=work,
            rework_minutes=rwmin,
            good=good,
            scrap=scrap,
            **dict(
                zip(
                    ["availability", "performance", "quality", "oee"],
                    [rounded(f, 4) if f is not None else None for f in factors],
                    strict=False,
                )
            ),
        )

    def materials(oid):
        result = []
        for r in sorted(U[str(oid)], key=lambda r: (r["product_id"], r["lot_id"])):
            batch = find(L, r["lot_id"])
            src = next(
                (z["order_id"] for z in Z.values() if z["lot_id"] == batch["lot_id"]), None
            )
            result.append(
                dict(
                    **r, lot=batch["lot"], order_id=src, materials=materials(src) if src else []
                )
            )
        return result

    if kind == "lots":
        find(L, i)

        def has(rows):
            return any(r["lot_id"] == int(i) or has(r["materials"]) for r in rows)

        return 200, dict(
            serials=sorted(
                [sn for sn, z in Z.items() if has(materials(z["order_id"]))],
                key=lambda sn: tuple(map(int, sn.split("-")[1:])),
            )
        )
    if kind in ("serials", "trace"):
        if i not in Z:
            raise LookupError
        z = Z[i]
        if kind == "trace":
            return 200, dict(
                serial=i, order_id=z["order_id"], materials=materials(z["order_id"])
            )
        if not post:
            return 200, z
        dt(b["at"])
        b["inspector"] = txt(b["inspector"])
        assert b["result"] in ("approved", "rejected")
        batch = find(L, z["lot_id"])
        if b["result"] == "rejected":
            need(not batch["reserved"], "LOT_RESERVED")
        z["status"] = b["result"]
        batch["blocked"] = not approved(batch)
        b["id"] = sum(len(v["inspections"]) for v in Z.values()) + 1
        z["inspections"].append(b)
        return 201, b
    if kind == "import":
        rows = b.splitlines()
        errors = []
        if not rows or rows[0] != "sku;name;type;unit_cost":
            errors.append(dict(line=1, code="INVALID_FIELD"))
        else:
            seen = {p["sku"].casefold() for p in P}
            for j, row in enumerate(rows[1:], 2):
                if not row:
                    continue
                sku = ""
                try:
                    sku, name, typ, amount = next(csv.reader([row], delimiter=";", strict=True))
                    if typ == "raw":
                        assert re.fullmatch(r"(\d+|\d{1,3}(\.\d{3})+)(,\d\d)?", amount)
                        whole, _, cents = amount.replace(".", "").partition(",")
                        price = int(whole) * 100 + int(cents or 0)
                    else:
                        assert not amount
                        price = None
                    p = product(dict(sku=sku, name=name, type=typ, unit_cost=price))
                    if p["sku"].casefold() in seen:
                        errors.append(dict(line=j, code="DUPLICATE_SKU"))
                    else:
                        add(P, p)
                except (AssertionError, ValueError, csv.Error):
                    errors.append(dict(line=j, code="INVALID_FIELD"))
                seen.add(sku.strip().casefold())
        if errors:
            return 422, dict(error="INVALID_CSV", lines=errors)
        return 201, dict(imported=sum(bool(row) for row in rows[1:]))
    if kind == "reports":
        status = q.get("status")
        assert status in [None, "draft", "released", "in_progress", "cancelled", "done"]
        data = [["id", "sku", "quantity", "status", "good", "scrap", "due"]]
        for o in Orders:
            if status and status != o["status"]:
                continue
            sku = find(P, o["product_id"])["sku"]
            if sku[0] in "=+-@":
                sku = "'" + sku
            data.append(
                [o["id"], sku, o["quantity"], o["status"], o["good"], o["scrap"], o["due"]]
            )
        return 200, writer(data)
    raise LookupError
