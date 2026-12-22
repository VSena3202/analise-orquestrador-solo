"""LLM falso (HTTP real, roteirizável) e app servido por um uvicorn real."""

import json
import select
import socket
import threading
import time
from collections import deque
from collections.abc import Callable
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any

import uvicorn
from fastapi import FastAPI

# Passos: bytes são enviados; Event é aguardado; HANG espera o app fechar a conexão;
# ABORT fecha sem terminar o corpo chunked.
HANG = "hang"
ABORT = "abort"
Step = bytes | threading.Event | str


def data(payload: object) -> bytes:
    return f"data: {json.dumps(payload, ensure_ascii=False)}\n\n".encode("utf-8", "replace")


def delta(content: str | None = None, finish: str | None = None, **extra: str) -> bytes:
    body: dict[str, object] = dict(extra)
    if content is not None:
        body["content"] = content
    return data({"choices": [{"delta": body, "finish_reason": finish}]})


DONE = b"data: [DONE]\n\n"


@dataclass
class Reply:
    steps: list[Step] = field(default_factory=lambda: [delta("ok"), DONE])
    status: int = 200


class FakeLLM:
    def __init__(self) -> None:
        self.replies: deque[Reply] = deque()
        self.requests: list[dict[str, Any]] = []
        self.client_closed = threading.Event()
        fake = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_POST(self) -> None:
                body = self.rfile.read(int(self.headers["Content-Length"]))
                fake.requests.append(
                    {"path": self.path, "headers": dict(self.headers), "body": json.loads(body)}
                )
                reply = fake.replies.popleft() if fake.replies else Reply()
                self.close_connection = True
                self.send_response(reply.status)
                self.send_header("Transfer-Encoding", "chunked")
                self.send_header("Connection", "close")
                self.end_headers()
                try:
                    for step in reply.steps:
                        if isinstance(step, bytes):
                            self.wfile.write(b"%x\r\n%s\r\n" % (len(step), step))
                            self.wfile.flush()
                            time.sleep(0.005)
                        elif isinstance(step, threading.Event):
                            step.wait(10)
                        elif step == HANG:
                            if select.select([self.connection], [], [], 10)[0]:
                                fake.client_closed.set()
                            return
                        else:
                            return
                    self.wfile.write(b"0\r\n\r\n")
                except OSError:
                    fake.client_closed.set()

            def log_message(self, format: str, *args: Any) -> None:
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_address[1]}"
        threading.Thread(
            target=self.server.serve_forever, kwargs={"poll_interval": 0.02}, daemon=True
        ).start()

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()


def serve(app: FastAPI) -> tuple[str, Callable[[], None]]:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    server = uvicorn.Server(uvicorn.Config(app, log_level="warning"))
    thread = threading.Thread(target=server.run, kwargs={"sockets": [sock]}, daemon=True)
    thread.start()
    deadline = time.monotonic() + 10
    while not server.started:
        assert thread.is_alive() and time.monotonic() < deadline
        time.sleep(0.01)

    def stop() -> None:
        server.should_exit = True
        thread.join(10)
        sock.close()
        assert not thread.is_alive()

    return f"http://127.0.0.1:{sock.getsockname()[1]}", stop
