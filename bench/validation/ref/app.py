import json
import os
import sqlite3
import time
from pathlib import Path

import httpx
from fastapi import FastAPI, HTTPException, Response
from fastapi.responses import HTMLResponse, StreamingResponse
from pydantic import BaseModel

app = FastAPI()
db = sqlite3.connect(os.environ["DB_PATH"], check_same_thread=False)
db.executescript("""
CREATE TABLE IF NOT EXISTS chats(id INTEGER PRIMARY KEY,title,created_at,activity);
CREATE TABLE IF NOT EXISTS messages(id INTEGER PRIMARY KEY,chat,role,content);
""")
db.row_factory = sqlite3.Row
busy: set[int] = set()


class Chat(BaseModel):
    title: str


class Send(BaseModel):
    content: str


@app.get("/")
async def home():
    return HTMLResponse(Path("index.html").read_text(encoding="utf8"))


@app.post("/api/chats", status_code=201)
async def create(body: Chat):
    if not body.title.strip():
        raise HTTPException(422)
    t = time.time_ns()
    i = db.execute("INSERT INTO chats VALUES(NULL,?,?,?)",
                   (body.title, str(t), t)).lastrowid
    db.commit()
    return {"id": i, "title": body.title, "created_at": str(t)}


@app.get("/api/chats")
async def chats():
    return [dict(r) for r in db.execute("SELECT * FROM chats ORDER BY activity DESC")]


@app.get("/api/chats/{i}")
async def read(i: int):
    row = db.execute("SELECT * FROM chats WHERE id=?", (i,)).fetchone()
    if not row:
        raise HTTPException(404)
    return dict(row) | {"messages": [dict(r) for r in db.execute(
        "SELECT id,role,content FROM messages WHERE chat=? ORDER BY id", (i,))]}


@app.delete("/api/chats/{i}")
async def delete(i: int):
    await read(i)
    db.execute("DELETE FROM messages WHERE chat=?", (i,))
    db.execute("DELETE FROM chats WHERE id=?", (i,))
    db.commit()
    return Response(status_code=204)


def save(i, role, text):
    key = db.execute("INSERT INTO messages VALUES(NULL,?,?,?)", (i, role, text)).lastrowid
    db.execute("UPDATE chats SET activity=? WHERE id=?", (time.time_ns(), i))
    db.commit()
    return key


def event(**data):
    return "data: " + json.dumps(data) + "\n\n"


async def generate(i, messages):
    try:
        payload = {"model": os.environ["LLM_MODEL"], "messages": messages, "stream": True}
        headers = {"Authorization": "Bearer " + os.environ["LLM_API_KEY"]}
        url = os.environ["LLM_BASE_URL"] + "/chat/completions"
        async with httpx.AsyncClient(timeout=45) as client:
            for attempt in range(3):
                async with client.stream("POST", url, headers=headers, json=payload) as r:
                    if r.status_code == 429 or r.status_code >= 500:
                        continue
                    r.raise_for_status()
                    text = ""
                    async for line in r.aiter_lines():
                        if not line.startswith("data:"):
                            continue
                        data = line[5:].strip()
                        if data == "[DONE]":
                            yield event(done=True, message_id=save(i, "assistant", text))
                            return
                        delta = json.loads(data)["choices"][0]["delta"]
                        chunk = delta.get("content")
                        if chunk:
                            text += chunk
                            yield event(delta=chunk)
                    break
    except (ValueError, httpx.HTTPError, KeyError, IndexError):
        yield event(error='LLM error')
        return
    finally:
        busy.discard(i)
    yield event(error="LLM error")


@app.post("/api/chats/{i}/messages")
async def send(i: int, body: Send):
    await read(i)
    if not body.content.strip() or len(body.content) > 4000:
        raise HTTPException(422)
    if i in busy:
        raise HTTPException(409)
    busy.add(i)
    save(i, "user", body.content)
    msgs = [{"role": m["role"], "content": m["content"]} for m in (await read(i))["messages"]]
    return StreamingResponse(generate(i, msgs), media_type="text/event-stream")
