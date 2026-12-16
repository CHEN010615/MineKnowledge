"""Loopback SSE fixtures for MineKnowledge's two chat transports."""

import argparse
import json
import re
import select
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock


def load_scenarios(path: Path) -> dict[str, list[str]]:
    scripts = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(scripts, dict) or not scripts:
        raise ValueError("invalid scenario file")
    actions = {"ok", "probe", "401", "429", "disconnect", "slow"}
    actions.update("redirect:" + target for target in scripts)
    for target, steps in scripts.items():
        if (
            not re.fullmatch(r"[A-Za-z0-9_-]+", target)
            or not isinstance(steps, list)
            or not steps
        ):
            raise ValueError("invalid scenario target")
        if not all(isinstance(step, str) and step in actions for step in steps):
            raise ValueError("invalid scenario action")
    return scripts


def valid_payload(body, anthropic: bool, probe: bool) -> bool:
    if not isinstance(body, dict):
        return False
    fields = {"model", "stream", "messages", "max_tokens"}
    if "system" in body:
        if not anthropic or probe or not isinstance(body["system"], str):
            return False
        fields.add("system")
    if body.keys() != fields:
        return False
    if (
        body["stream"] is not True
        or not isinstance(body["model"], str)
        or not body["model"].strip()
    ):
        return False
    budget = body["max_tokens"]
    if type(budget) is not int or budget <= 0:
        return False
    messages = body["messages"]
    if probe:
        return budget == 8 and messages == [{"role": "user", "content": "Reply OK."}]
    if not isinstance(messages, list) or not messages:
        return False
    roles = ("user", "assistant") if anthropic else ("system", "user", "assistant")
    return all(
        isinstance(item, dict)
        and item.keys() == {"role", "content"}
        and item["role"] in roles
        and isinstance(item["content"], str)
        for item in messages
    )


class Vendor(ThreadingHTTPServer):
    def __init__(self, port: int, scripts: dict[str, list[str]]):
        self.scripts = scripts
        self.paths: dict[str, list[str]] = {name: [] for name in scripts}
        self.lock = Lock()
        super().__init__(("127.0.0.1", port), Handler)


class Handler(BaseHTTPRequestHandler):
    server: Vendor

    def log_message(self, format, *args):
        # BaseHTTPRequestHandler logs the raw request line, including any query string.
        pass

    def handle(self):
        try:
            super().handle()
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            # A cancelled client can close the socket during any write.
            self.close_connection = True

    def parse_request(self) -> bool:
        if not super().parse_request():
            return False
        if (self.command, self.path) in (("GET", "/_stats"), ("POST", "/_reset")):
            return True

        route = re.match(r"/([^/?#]+)(.*)", self.path)
        if not route or route[1] not in self.server.scripts:
            self.send_error(404)
            return False
        target, suffix = route.groups()
        valid = self.command == "POST" and suffix in (
            "/v1/chat/completions",
            "/v1/messages",
        )
        # Count misdirected requests before method dispatch, without retaining untrusted paths.
        with self.server.lock:
            paths = self.server.paths[target]
            steps = self.server.scripts[target]
            self.step = steps[min(len(paths), len(steps) - 1)]
            paths.append(self.path if valid else "invalid")
        if not valid:
            self.send_error(404)
            return False
        self.suffix = suffix
        return True

    def do_GET(self):
        with self.server.lock:
            stats = json.dumps(
                {
                    name: {"count": len(paths), "paths": paths}
                    for name, paths in self.server.paths.items()
                }
            )
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(stats.encode())

    def do_POST(self):
        if self.path == "/_reset":
            with self.server.lock:
                for paths in self.server.paths.values():
                    paths.clear()
            self.send_response(204)
            self.end_headers()
            return

        step = self.step
        anthropic = self.suffix == "/v1/messages"
        bearer = self.headers["Authorization"]
        api_key = self.headers["x-api-key"]
        if anthropic:
            authorized = (
                not bearer
                and api_key
                and self.headers["anthropic-version"] == "2023-06-01"
            )
        else:
            authorized = (
                not api_key
                and bearer
                and bearer.startswith("Bearer ")
                and bearer[7:].strip()
            )
        if not authorized:
            self.send_error(401)
            return

        length = self.headers["Content-Length"]
        if not length or not length.isdecimal():
            self.send_error(400)
            return
        try:
            body = json.loads(self.rfile.read(int(length)))
        except (ValueError, RecursionError, OverflowError):
            self.send_error(400)
            return
        if not valid_payload(body, anthropic, step == "probe"):
            self.send_error(400)
            return
        if step in ("401", "429"):
            self.send_response(int(step))
            self.end_headers()
        elif step.startswith("redirect:"):
            self.send_response(307)
            self.send_header(
                "Location", "/" + step.removeprefix("redirect:") + self.suffix
            )
            self.end_headers()
        else:
            self.stream(anthropic, step)

    def stream(self, anthropic: bool, step: str):
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream; charset=utf-8")
        self.end_headers()
        chunks = ["OK"] if step == "probe" else ["模拟回答", " [1]"]
        for i, text in enumerate(chunks):
            if i:
                # Both idle limits (15 s probe, 60 s answer) expire before 65 s.
                ready, _, _ = select.select(
                    [self.connection], [], [], 65 if step == "slow" else 0.05
                )
                if ready:
                    return
            delta: dict[str, object]
            if anthropic:
                delta = {
                    "type": "content_block_delta",
                    "delta": {"type": "text_delta", "text": text},
                }
                event = "event: content_block_delta\n"
            else:
                delta = {"choices": [{"delta": {"content": text}}]}
                event = ""
            data = json.dumps(delta, ensure_ascii=False)
            self.wfile.write(f"{event}data: {data}\n\n".encode())
            if step == "disconnect":
                return
        if anthropic:
            self.wfile.write(b'event: message_stop\ndata: {"type":"message_stop"}\n\n')
        else:
            self.wfile.write(b"data: [DONE]\n\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("scenarios", type=Path)
    parser.add_argument("--port", type=int, default=18081)
    args = parser.parse_args()
    scripts = load_scenarios(args.scenarios)
    with Vendor(args.port, scripts) as server:
        print(f"http://127.0.0.1:{server.server_port}", flush=True)
        server.serve_forever()
