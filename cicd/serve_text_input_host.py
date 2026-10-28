"""Host side of the on-headset Blueprint text_input round trip.

Publishes one ``text_input`` row, waits for the headset's string
BlueprintEvent, echoes the accepted text back through the row's ``value``
binding, and records what it received in ``--result`` (JSON). Driven by
``cicd/10_blueprint_text_input.sh``.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import socket
import time

from operator_xr import Blueprint, BlueprintComponent, XrSession
from operator_xr.session import BridgeConfig

BLUEPRINT_ID = "cicd.text_input"
ACTION = "prompt.submit"
MAX_LENGTH = 40
ECHO_PREFIX = "host:"


def _udp_port() -> int:
    with socket.socket(type=socket.SOCK_DGRAM) as sock:
        sock.bind(("0.0.0.0", 0))
        return int(sock.getsockname()[1])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--result", type=Path, required=True)
    parser.add_argument("--timeout", type=float, default=240.0)
    args = parser.parse_args()
    config = BridgeConfig(name="operator_text_input_test", pose_port=args.port,
        discovery_port=_udp_port(), pose_udp_port=_udp_port(), telemetry_port=args.port + 2)
    result: dict = {"connected": False, "events": []}
    with XrSession(config) as session:
        blueprint = session.blueprint
        blueprint.set_blueprint(Blueprint(blueprint_id=BLUEPRINT_ID, components=(
            BlueprintComponent.text_input("prompt", title="Prompt", action=ACTION,
                value_binding="prompt.text", available_binding="prompt.ready",
                placeholder="Type a prompt", max_length=MAX_LENGTH),
        )))
        blueprint.update({"prompt.text": "", "prompt.ready": True})
        print(f"text_input host listening on {args.port}", flush=True)
        deadline = time.monotonic() + args.timeout
        echoed_at = None
        while time.monotonic() < deadline:
            result["connected"] = result["connected"] or bool(session.stats().connected)
            event = blueprint.poll_event(timeout=0.25)
            if event is not None and event.component_id == "prompt" and event.action == ACTION:
                # The host owns trimming and validation of free text.
                text = str(event.value).strip()[:MAX_LENGTH]
                result["events"].append({"value": event.value, "sequence": event.sequence})
                print(f"received text_input event: {event.value!r}", flush=True)
                if text:
                    blueprint.update({"prompt.text": ECHO_PREFIX + text})
                    result["echoed"] = ECHO_PREFIX + text
                    echoed_at = time.monotonic()
            # Keep serving briefly so the headset observes the echoed state.
            if echoed_at is not None and time.monotonic() - echoed_at > 5.0:
                break
        blueprint.clear()
    args.result.write_text(json.dumps(result))
    return 0 if result.get("echoed") else 1


if __name__ == "__main__":
    raise SystemExit(main())
