"""LLM falso: servidor HTTP real, em thread, com um roteiro por requisição."""

import json
import socket
import threading
from collections.abc import Callable
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from typing import Any


def chunk(content: str | None = None, finish: str | None = None, **delta: Any) -> bytes:
    if content is not None:
        delta["content"] = content
    event = {"choices": [{"delta": delta, "finish_reason": finish}]}
    return b"data: " + json.dumps(event, ensure_ascii=False).encode() + b"\n\n"


DONE = b"data: [DONE]\n\n"


@dataclass
class Script:
    """parts são enviados em ordem; um Event pausa o envio até ser acionado."""

    parts: list[bytes | threading.Event] = field(default_factory=list)
    status: int = 200
    truncated: bool = False  # corta um corpo chunked no meio
    hang: bool = False  # mantém a conexão aberta até o cliente fechar
    client_closed: threading.Event = field(default_factory=threading.Event)
    started: threading.Event = field(default_factory=threading.Event)


def reply(*texts: str) -> Script:
    return Script([*(chunk(t) for t in texts), DONE])


@dataclass
class Request:
    path: str
    authorization: str | None
    body: dict[str, Any]


class FakeLLM:
    def __init__(self) -> None:
        self.scripts: list[Script] = []
        self.requests: list[Request] = []
        fake = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_POST(self) -> None:
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                fake.requests.append(Request(self.path, self.headers["Authorization"], body))
                script = fake.scripts.pop(0) if fake.scripts else reply("ok")
                fake.serve(self, script)

            def log_message(self, format: str, *args: Any) -> None:
                pass

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.url = f"http://127.0.0.1:{self.server.server_port}/v1"
        self.thread = threading.Thread(target=self.server.serve_forever, args=(0.01,))
        self.thread.start()

    def serve(self, handler: BaseHTTPRequestHandler, script: Script) -> None:
        handler.close_connection = True
        handler.send_response(script.status)
        handler.send_header("Content-Type", "text/event-stream")
        handler.send_header("Connection", "close")
        if script.truncated:
            handler.send_header("Transfer-Encoding", "chunked")
        handler.end_headers()
        script.started.set()
        write: Callable[[bytes], object] = handler.wfile.write
        try:
            for part in script.parts:
                if isinstance(part, threading.Event):
                    part.wait(5)
                    continue
                write(b"%x\r\n%s\r\n" % (len(part), part) if script.truncated else part)
                handler.wfile.flush()
            if script.hang:
                wait_for_close(handler.connection, script.client_closed)
        except OSError:
            script.client_closed.set()

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join()


def wait_for_close(connection: socket.socket, closed: threading.Event) -> None:
    connection.settimeout(5)
    try:
        if connection.recv(1) == b"":
            closed.set()
    except TimeoutError:
        pass
    except OSError:
        closed.set()
