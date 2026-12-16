import json
import unittest
from http.client import HTTPConnection
from urllib.parse import urlsplit

from acceptance import check_requests, verified_versions
from vendor import fixture


class AcceptanceTests(unittest.TestCase):
    def test_b_rejects_credentials_for_a_in_both_protocols(self):
        body = json.dumps(
            {
                "model": "model-b",
                "stream": True,
                "max_tokens": 42,
                "messages": [{"role": "user", "content": "sample"}],
            }
        )
        with fixture() as address:
            port = urlsplit(address).port
            client = HTTPConnection("127.0.0.1", port, timeout=3)
            self.addCleanup(client.close)
            for protocol in ("chat/completions", "messages"):
                for target, expected in (("a", 401), ("b", 200)):
                    key = f"m3-{port}-{target}"
                    headers = (
                        {"x-api-key": key, "anthropic-version": "2023-06-01"}
                        if protocol == "messages"
                        else {"Authorization": "Bearer " + key}
                    )
                    client.request("POST", "/b/v1/" + protocol, body, headers)
                    with (
                        client.getresponse() as response,
                        self.subTest(protocol=protocol, target=target),
                    ):
                        self.assertEqual(response.status, expected)
                        response.read()
            client.request("GET", "/_stats")
            with client.getresponse() as response:
                stats = response.read()
            self.assertNotIn(b"m3-", stats)
            self.assertEqual(json.loads(stats)["b"]["count"], 4)

    def test_request_paths_and_zero_traffic(self):
        paths = {
            "a": ["/a/v1/chat/completions"] * 3,
            "b": ["/b/v1/messages"],
            "limit": [],
            "slow": ["/slow/v1/messages"],
            "probe": ["/probe/v1/chat/completions"],
        }
        stats = {k: {"count": len(v), "paths": v} for k, v in paths.items()}
        check_requests(stats, "openai")
        stats["limit"] = {"count": 1, "paths": ["invalid"]}
        with self.assertRaises(ValueError):
            check_requests(stats, "openai")
        stats["limit"] = {"count": 0, "paths": []}
        stats["a"]["count"] = 4
        with self.assertRaises(ValueError):
            check_requests(stats, "openai")

    def test_no_lock_for_missing_or_partial_run(self):
        stages = ["ui", "openai", "anthropic", "offline", "upgrade"]
        for n in range(len(stages)):
            with self.assertRaises(ValueError):
                verified_versions(stages[:n], "0.1.0")
        lock = verified_versions(stages, "0.1.0")
        self.assertIn('[mk-core]\nversion = "0.3.0"', lock)
        self.assertIn('[mk-app-ios]\nversion = "0.1.0"', lock)
        self.assertIn("4cecd1423e8bb536526a85fe08281a4c8eae58ec", lock)
        self.assertNotIn("mk-app-android", lock)
