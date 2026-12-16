"""Per-scenario instance of the loopback streaming vendor."""

import sys
from contextlib import contextmanager
from pathlib import Path
from threading import Thread

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "mock-vendor"))
from server import Handler, Vendor, load_scenarios


class FixtureHandler(Handler):
    def do_POST(self):
        if self.path != "/_reset":
            # The parent already counted the request. Never persist credentials.
            target = self.path.split("/")[1]
            key = f"m3-{self.server.server_port}-{target}"
            valid = (
                self.headers["x-api-key"] == key
                if self.suffix == "/v1/messages"
                else self.headers["Authorization"] == "Bearer " + key
            )
            if not valid:
                self.send_error(401)
                return
        super().do_POST()


@contextmanager
def fixture():
    scripts = Path(__file__).resolve().parents[1] / "mock-vendor/scenarios.json"
    with Vendor(0, load_scenarios(scripts)) as server:
        server.RequestHandlerClass = FixtureHandler
        thread = Thread(target=server.serve_forever)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}"
        finally:
            server.shutdown()
            thread.join()
