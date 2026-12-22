import json
import threading
import time
from collections.abc import Iterator
from pathlib import Path
from typing import Any

import httpx
import pytest
import uvicorn

from app.config import Settings
from app.main import create_app
from tests.fake_llm import FakeLLM

API_KEY = "sk-teste-super-secreta"


@pytest.fixture(autouse=True)
def clean_env(monkeypatch: pytest.MonkeyPatch) -> None:
    for name in ("LLM_BASE_URL", "LLM_API_KEY", "LLM_MODEL", "DB_PATH"):
        monkeypatch.delenv(name, raising=False)
    for name in ("HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY", "http_proxy", "https_proxy"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("NO_PROXY", "*")


@pytest.fixture
def llm() -> Iterator[FakeLLM]:
    fake = FakeLLM()
    yield fake
    fake.close()


@pytest.fixture
def settings(llm: FakeLLM, tmp_path: Path) -> Settings:
    return Settings(
        db_path=str(tmp_path / "sub" / "dir" / "chat.db"),
        llm_base_url=llm.url + "/",
        llm_api_key=API_KEY,
        llm_model="modelo-falso",
        retry_backoffs=(0.01, 0.02),
        read_timeout=5,
    )


class Server:
    def __init__(self, settings: Settings) -> None:
        self.app = create_app(settings)
        config = uvicorn.Config(self.app, port=0, log_level="warning", timeout_graceful_shutdown=2)
        self.server = uvicorn.Server(config)
        self.thread = threading.Thread(target=self.server.run)
        self.thread.start()
        wait_until(lambda: self.server.started)
        port = self.server.servers[0].sockets[0].getsockname()[1]
        self.client = httpx.Client(base_url=f"http://127.0.0.1:{port}", timeout=5, trust_env=False)

    def stop(self) -> None:
        self.client.close()
        self.server.should_exit = True
        self.thread.join(10)

    def new_chat(self, title: str = "chat") -> int:
        response = self.client.post("/api/chats", json={"title": title})
        assert response.status_code == 201
        return int(response.json()["id"])

    def send(self, chat_id: int, content: str = "oi") -> list[dict[str, Any]]:
        url = f"/api/chats/{chat_id}/messages"
        response = self.client.post(url, json={"content": content})
        assert response.status_code == 200, response.text
        return parse_events(response.text)

    def messages(self, chat_id: int) -> list[tuple[str, str]]:
        chat = self.client.get(f"/api/chats/{chat_id}").json()
        return [(m["role"], m["content"]) for m in chat["messages"]]


def parse_events(text: str) -> list[dict[str, Any]]:
    blocks = (block.strip() for block in text.split("\n\n"))
    return [json.loads(block.removeprefix("data: ")) for block in blocks if block]


def wait_until(condition: Any, timeout: float = 5) -> None:
    deadline = time.monotonic() + timeout
    while not condition():
        assert time.monotonic() < deadline, "tempo esgotado"
        time.sleep(0.005)


@pytest.fixture
def server(settings: Settings) -> Iterator[Server]:
    running = Server(settings)
    yield running
    running.stop()
