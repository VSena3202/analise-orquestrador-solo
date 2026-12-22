from collections.abc import Iterator
from pathlib import Path

import httpx
import pytest

from app.main import create_app
from app.settings import Settings
from tests.fake import FakeLLM, serve


@pytest.fixture
def llm() -> Iterator[FakeLLM]:
    fake = FakeLLM()
    yield fake
    fake.close()


@pytest.fixture
def settings(tmp_path: Path, llm: FakeLLM) -> Settings:
    static = tmp_path / "static"
    static.mkdir()
    (static / "index.html").write_text("<p>oi</p>", encoding="utf-8")
    return Settings(
        db_path=str(tmp_path / "sub" / "chat.db"),
        llm_base_url=llm.url + "/",
        llm_api_key="segredo-123",
        llm_model="modelo-x",
        backoff=(0.01, 0.02),
        static_dir=static,
    )


@pytest.fixture
def client(settings: Settings) -> Iterator[httpx.Client]:
    url, stop = serve(create_app(settings))
    with httpx.Client(base_url=url, timeout=10) as http:
        yield http
    stop()
