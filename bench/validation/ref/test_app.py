import os

os.environ.update(DB_PATH=":memory:", LLM_API_KEY="fake", LLM_BASE_URL="http://fake", LLM_MODEL="fake")


def test_app(monkeypatch):
    import httpx
    from fastapi.testclient import TestClient

    import app
    client = TestClient(app.app)
    def fake(req):
        mode = req.headers["Authorization"]
        if mode.endswith("429"):
            return httpx.Response(429)
        if mode.endswith("400"):
            return httpx.Response(400)
        return httpx.Response(200, text=': start\n\ndata: {"choices":[{"delta":{"content":"ok"}}]}\n\ndata: [DONE]\n\n')
    orig = httpx.AsyncClient
    monkeypatch.setattr(httpx,"AsyncClient",lambda **kw: orig(transport=httpx.MockTransport(fake),**kw))
    assert client.get("/").is_success
    path = "/api/chats"
    assert client.post(path,json={"title":" "}).status_code==422
    i = client.post(path,json={"title":"Test"}).json()["id"]
    assert client.get(path).json()[0]["id"]==i
    url = path+f"/{i}"
    def send(text):
        return client.post(url+"/messages",json={"content":text})
    assert send("").status_code==422
    app.busy.add(i)
    assert send("X").status_code==409
    app.busy.clear()
    assert "ok" in send("X").text
    for code in ("429","400"):
        monkeypatch.setenv("LLM_API_KEY",code)
        assert "error" in send("X").text
    assert client.delete(url).status_code==204
    assert client.get(url).status_code==404
