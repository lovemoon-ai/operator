"""Copy the relay's focused-robot Annex-B stream to stdout.

Spawned by the relay's own upstream bridge as a ``VideoFeedConfig.command``
source; the bridge respawns it with backoff if it exits.
"""

from __future__ import annotations

import socket
import sys


def main(argv: list[str] | None = None) -> int:
    args = sys.argv[1:] if argv is None else argv
    if len(args) != 2:
        print("usage: python -m operator_xr.relay.video_pipe HOST PORT", file=sys.stderr)
        return 2
    out = sys.stdout.buffer
    with socket.create_connection((args[0], int(args[1])), timeout=5.0) as sock:
        sock.settimeout(None)
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                return 0
            out.write(chunk)
            out.flush()


if __name__ == "__main__":
    raise SystemExit(main())
