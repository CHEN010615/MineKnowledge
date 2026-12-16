import json
import subprocess
import sys
import unittest
from http.client import HTTPConnection
from pathlib import Path
from socket import timeout
from tempfile import TemporaryDirectory

ROOT = Path(__file__).parent
OPENAI = "/v1/chat/completions"
ANTHROPIC = "/v1/messages"
QUESTION = {"role": "user", "content": "private-question"}
SYSTEM = {"role": "system", "content": "private-system"}
AUTH = {"Authorization": "Bearer synthetic-test-value"}
CLAUDE = {"x-api-key": "synthetic-test-value", "anthropic-version": "2023-06-01"}


class VendorTest(unittest.TestCase):
    def setUp(self):
        self.process = subprocess.Popen(
            [
                sys.executable,
                str(ROOT / "server.py"),
                str(ROOT / "scenarios.json"),
                "--port",
                "0",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        self.addCleanup(self.stop_server)
        assert self.process.stdout is not None
        address = self.process.stdout.readline().strip()
        self.assertRegex(address, r"^http://127\.0\.0\.1:\d+$")
        self.port = int(address.split(":")[-1])

    def stop_server(self):
        self.process.terminate()
        out, err = self.process.communicate(timeout=5)
        self.assertEqual((out, err), ("", ""))

    def request(self, method, path, body=None, headers=None):
        connection = HTTPConnection("127.0.0.1", self.port, timeout=2)
        self.addCleanup(connection.close)
        if body is None:
            connection.request(method, path)
        else:
            connection.request(
                method,
                path,
                json.dumps(body),
                {"Content-Type": "application/json", **headers},
            )
        response = connection.getresponse()
        self.addCleanup(response.close)
        return response

    def chat(self, target, route=OPENAI):
        messages = [QUESTION]
        body = {
            "model": "sample",
            "stream": True,
            "max_tokens": 42,
            "messages": messages,
        }
        if route == ANTHROPIC:
            body["system"] = SYSTEM["content"]
        else:
            messages.insert(0, SYSTEM)
        return self.request(
            "POST", "/" + target + route, body, CLAUDE if route == ANTHROPIC else AUTH
        )

    def stats(self):
        response = self.request("GET", "/_stats")
        self.assertEqual(response.status, 200)
        return json.load(response)

    def events(self, response):
        self.assertEqual(response.status, 200)
        self.assertEqual(response.headers.get_content_type(), "text/event-stream")
        chunks = response.read().decode().split("\n\n")
        self.assertEqual(chunks.pop(), "")
        return [chunk.splitlines() for chunk in chunks]

    def test_openai_stream(self):
        first, second, end = self.events(self.chat("b"))
        self.assertEqual(end, ["data: [DONE]"])
        for lines, text in [(first, "模拟回答"), (second, " [1]")]:
            self.assertEqual(len(lines), 1)
            self.assertTrue(lines[0].startswith("data: "))
            self.assertEqual(
                json.loads(lines[0][6:])["choices"][0]["delta"]["content"], text
            )

    def test_anthropic_stream(self):
        first, second, end = self.events(self.chat("b", ANTHROPIC))
        for lines, text in [(first, "模拟回答"), (second, " [1]")]:
            self.assertEqual(lines[0], "event: content_block_delta")
            self.assertEqual(
                json.loads(lines[1].removeprefix("data: ")),
                {
                    "type": "content_block_delta",
                    "delta": {"type": "text_delta", "text": text},
                },
            )
        self.assertEqual(end[0], "event: message_stop")
        self.assertEqual(
            json.loads(end[1].removeprefix("data: ")), {"type": "message_stop"}
        )

    def test_auth_and_rate_limit(self):
        for route in (OPENAI, ANTHROPIC):
            self.assertEqual(self.chat("auth", route).status, 401)
            self.assertEqual(self.chat("limit", route).status, 429)

    def test_disconnect_keeps_partial_answer_without_end_marker(self):
        for route in (OPENAI, ANTHROPIC):
            events = self.events(self.chat("cut", route))
            self.assertEqual(len(events), 1)
            self.assertIn("模拟回答", events[0][-1])

    def test_idle_stream_can_be_cancelled_while_other_requests_run(self):
        for route in (OPENAI, ANTHROPIC):
            response = self.chat("slow", route)
            self.assertEqual(response.status, 200)
            if route == ANTHROPIC:
                self.assertEqual(response.readline(), b"event: content_block_delta\n")
            self.assertIn("模拟回答", response.readline().decode())
            self.assertEqual(response.readline(), b"\n")
            self.assertEqual(self.chat("auth").status, 401)
            with self.assertRaises(timeout):
                response.read(1)
            response.close()

    def test_redirect_names_the_second_target_without_contacting_it(self):
        for route in (OPENAI, ANTHROPIC):
            response = self.chat("move", route)
            self.assertEqual(response.status, 307)
            self.assertEqual(response.getheader("Location"), "/b" + route)
        self.assertEqual(self.stats()["b"], {"count": 0, "paths": []})

    def test_script_per_target_stats_and_reset(self):
        self.assertEqual(self.chat("a").status, 200)
        self.assertEqual(self.chat("b").status, 200)
        self.assertEqual(self.chat("a", ANTHROPIC).status, 200)
        self.assertEqual(self.chat("a").status, 429)
        self.assertEqual(self.chat("a").status, 429)
        stats = self.stats()
        self.assertEqual(
            stats["a"],
            {
                "count": 4,
                "paths": [
                    "/a/v1/chat/completions",
                    "/a/v1/messages",
                    "/a/v1/chat/completions",
                    "/a/v1/chat/completions",
                ],
            },
        )
        self.assertEqual(stats["b"], {"count": 1, "paths": ["/b/v1/chat/completions"]})
        self.assertEqual(self.request("POST", "/_reset").status, 204)
        self.assertTrue(
            all(item == {"count": 0, "paths": []} for item in self.stats().values())
        )
        self.assertEqual(self.chat("a").status, 200)

    def test_probe_rejects_history_system_or_a_larger_budget(self):
        messages = [{"role": "user", "content": "Reply OK."}]
        body = {
            "model": "sample",
            "stream": True,
            "max_tokens": 8,
            "messages": messages,
        }
        for route, headers in ((OPENAI, AUTH), (ANTHROPIC, CLAUDE)):
            path = "/probe" + route
            self.assertEqual(self.request("POST", path, body, headers).status, 200)
            for change in (
                {"messages": [QUESTION] + messages},
                {"system": "private-system"},
                {"max_tokens": 9},
            ):
                self.assertEqual(
                    self.request("POST", path, body | change, headers).status, 400
                )

    def test_wrong_protocol_or_invalid_request_never_leaks_into_stats(self):
        body = {
            "model": "sample",
            "stream": True,
            "max_tokens": 42,
            "messages": [QUESTION],
        }
        self.assertEqual(self.request("POST", "/b" + OPENAI, body, CLAUDE).status, 401)
        self.assertEqual(self.request("POST", "/b" + ANTHROPIC, body, AUTH).status, 401)
        changes: list[dict[str, object]] = [
            {"stream": False},
            {"messages": []},
            {"model": ""},
            {"max_tokens": True},
            {"messages": [SYSTEM, QUESTION]},
            {"extra": "private-field"},
        ]
        for change in changes:
            self.assertEqual(
                self.request("POST", "/b" + ANTHROPIC, body | change, CLAUDE).status,
                400,
            )
        stats = self.stats()
        self.assertEqual(stats["b"]["count"], 8)
        self.assertNotIn("private-", json.dumps(stats))
        self.assertNotIn("synthetic-test-value", json.dumps(stats))

    def test_misdirected_requests_count_without_recording_untrusted_paths(self):
        for path in ("/chat/completions", "/v1/v1/messages", OPENAI + "?private-query"):
            self.assertEqual(self.chat("b", path).status, 404)
        self.assertEqual(self.request("GET", "/b/v1/messages").status, 404)
        self.assertEqual(self.request("GET", "/b/private-path").status, 404)
        self.assertEqual(self.stats()["b"], {"count": 5, "paths": ["invalid"] * 5})
        self.assertEqual(self.stats()["a"], {"count": 0, "paths": []})

    def test_rejects_mixed_credentials_or_wrong_anthropic_version(self):
        body = {
            "model": "sample",
            "stream": True,
            "max_tokens": 42,
            "messages": [QUESTION],
        }
        for path in ("/b" + OPENAI, "/b" + ANTHROPIC):
            self.assertEqual(
                self.request("POST", path, body, AUTH | CLAUDE).status, 401
            )
        headers = CLAUDE | {"anthropic-version": "invalid"}
        self.assertEqual(
            self.request("POST", "/b" + ANTHROPIC, body, headers).status, 401
        )


class ConfigurationTest(unittest.TestCase):
    def test_bad_script_fails_before_listening(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "invalid.json"
            scripts: list[dict[str, list[str]]] = [
                {},
                {"a": []},
                {"a": ["typo"]},
                {"a": ["redirect:missing"]},
                {"a/b": ["ok"]},
            ]
            for script in scripts:
                path.write_text(json.dumps(script))
                result = subprocess.run(
                    [sys.executable, str(ROOT / "server.py"), str(path), "--port", "0"],
                    check=False,
                    capture_output=True,
                    timeout=3,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(b"invalid scenario", result.stderr)
                self.assertEqual(result.stdout, b"")
