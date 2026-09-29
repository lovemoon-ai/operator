"""Relay-local servers: robot asset proxy and the upstream video pipe."""

from __future__ import annotations

import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import logging
import re
import socket
import threading
import urllib.request

from .policy import AssetRoute

log = logging.getLogger("operator_xr.relay")

_ASSET_PATH = re.compile(r"/blueprint-assets/([0-9a-f]{64})\.glb")
MAX_ASSET_BYTES = 256 * 1024 * 1024


class AssetProxy:
    """Serves ``/blueprint-assets/<sha256>.glb`` on behalf of the owning robot.

    The headset fetches ``robot_model`` assets from the host it is connected
    to, i.e. the relay. Assets are content addressed, so the proxy fetches the
    bytes from the robot that declared the hash and verifies size and SHA-256
    before answering; it never serves anything it has not verified.
    """

    def __init__(self, *, host: str = "0.0.0.0", port: int = 0, fetch_timeout: float = 15.0) -> None:
        self._routes: dict[str, AssetRoute] = {}
        self._cache: dict[str, bytes] = {}
        self._lock = threading.Lock()
        self._fetch_timeout = fetch_timeout
        owner = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):  # noqa: N802 - http.server API
                match = _ASSET_PATH.fullmatch(self.path)
                if match is None:
                    self.send_error(404)
                    return
                status, body = owner._resolve(match.group(1))
                if body is None:
                    self.send_error(status)
                    return
                self.send_response(200)
                self.send_header("Content-Type", "model/gltf-binary")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *_args):
                return

        self._server = ThreadingHTTPServer((host, port), Handler)
        self._server.daemon_threads = True
        self._thread = threading.Thread(target=self._server.serve_forever, name="relay-assets", daemon=True)

    @property
    def port(self) -> int:
        return int(self._server.server_address[1])

    def start(self) -> "AssetProxy":
        self._thread.start()
        return self

    def close(self) -> None:
        self._server.shutdown()
        self._server.server_close()

    def register(self, route: AssetRoute) -> None:
        with self._lock:
            self._routes[route.sha256] = route

    def _resolve(self, sha: str) -> tuple[int, bytes | None]:
        with self._lock:
            cached = self._cache.get(sha)
            route = self._routes.get(sha)
        if cached is not None:
            return 200, cached
        if route is None or not 0 < route.size <= MAX_ASSET_BYTES:
            return 404, None
        url = f"http://{route.host}:{route.port}/blueprint-assets/{sha}.glb"
        try:
            with urllib.request.urlopen(url, timeout=self._fetch_timeout) as response:
                body = response.read(route.size + 1)
        except OSError as error:
            log.warning("asset %s from %s failed: %s", sha[:12], route.host, error)
            return 502, None
        if len(body) != route.size or hashlib.sha256(body).hexdigest() != sha:
            log.warning("asset %s from %s failed verification", sha[:12], route.host)
            return 502, None
        with self._lock:
            self._cache[sha] = body
        return 200, body


class AnnexBPipe:
    """Local TCP server the upstream bridge's command video source reads.

    ``python -m operator_xr.relay.video_pipe HOST PORT`` connects here and
    copies the stream to stdout, which ``VideoFeedConfig.command`` expects.
    """

    def __init__(self, *, host: str = "127.0.0.1", port: int = 0) -> None:
        self._listener = socket.create_server((host, port))
        self._clients: list[socket.socket] = []
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._accept, name="relay-video-pipe", daemon=True)

    @property
    def address(self) -> tuple[str, int]:
        host, port = self._listener.getsockname()[:2]
        return str(host), int(port)

    def start(self) -> "AnnexBPipe":
        self._thread.start()
        return self

    def close(self) -> None:
        self._stop.set()
        try:
            self._listener.close()
        except OSError:
            pass
        with self._lock:
            for client in self._clients:
                client.close()
            self._clients.clear()

    def _accept(self) -> None:
        while not self._stop.is_set():
            try:
                client, _ = self._listener.accept()
            except OSError:
                return
            with self._lock:
                self._clients.append(client)

    @property
    def clients(self) -> int:
        with self._lock:
            return len(self._clients)

    def write(self, data: bytes) -> None:
        with self._lock:
            alive = []
            for client in self._clients:
                try:
                    client.sendall(data)
                except OSError:
                    client.close()
                    continue
                alive.append(client)
            self._clients = alive
