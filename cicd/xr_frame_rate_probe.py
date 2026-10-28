#!/usr/bin/env python3
"""Raw TCP tap before the real SDK's latest-only publication; no robot adapter.

Run the headset with an explicit localhost endpoint forwarded to --port.
A JSONL row includes every complete wire frame and its host receipt clock.
"""
from __future__ import annotations
import argparse
import json
from pathlib import Path
import signal
import socket
import struct
import threading
import time

from operator_xr import BridgeConfig, XrSession


def unused_port(kind=socket.SOCK_STREAM):
    with socket.socket(type=kind) as sock:
        sock.bind(("127.0.0.1", 0))
        return sock.getsockname()[1]


def read_exact(sock, count):
    data = bytearray()
    while len(data) < count:
        block = sock.recv(count - len(data))
        if not block:
            raise EOFError
        data.extend(block)
    return bytes(data)


def read_command(sock):
    header = read_exact(sock, 4)
    command_size = struct.unpack("<i", header)[0]
    if not 0 <= command_size <= 65536:
        raise ValueError("invalid command length")
    command = read_exact(sock, command_size)
    length = read_exact(sock, 4)
    size = struct.unpack("<i", length)[0]
    if not 0 <= size <= 16 * 1024 * 1024:
        raise ValueError("invalid payload length")
    payload = read_exact(sock, size)
    return command.decode(), payload, header + command + length + payload


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=34821)
    parser.add_argument("--streams", default="head,controllers,hands")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    stop = threading.Event()
    for signum in (signal.SIGINT, signal.SIGTERM):
        signal.signal(signum, lambda *_: stop.set())
    config = BridgeConfig(name="XR frame-rate diagnostics (no robot)",
        pose_port=unused_port(), discovery_port=unused_port(socket.SOCK_DGRAM),
        pose_udp_port=unused_port(socket.SOCK_DGRAM), telemetry_port=unused_port(),
        streams=tuple(args.streams.split(",")), discovery_unicast_targets=("127.0.0.1",))
    args.output.mkdir(parents=True, exist_ok=True)
    session = XrSession(config).start()
    peers = []
    workers = []
    def serve(headset, number):
        rows = []
        peers.append(headset)
        # A headset can establish TCP and then pause behind system setup for
        # minutes. Start the SDK's five-second Hello deadline only once a
        # complete first command is available at the tap.
        try:
            first_command = read_command(headset)
        except (EOFError, OSError):
            headset.close()
            return
        sdk = socket.create_connection(("127.0.0.1", config.pose_port))
        sdk.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        headset.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        peers.append(sdk)
        def downstream():
            try:
                while not stop.is_set():
                    block = sdk.recv(65536)
                    if not block: break
                    headset.sendall(block)
            except OSError:
                pass
        relay = threading.Thread(target=downstream, daemon=True)
        relay.start()
        try:
            pending = first_command
            while not stop.is_set():
                command, payload, wire = pending
                if command != "XrStateFrame":
                    print(json.dumps({"connection": number, "command": command,
                                      "payload_bytes": len(payload)}), flush=True)
                receipt = time.monotonic_ns()
                if command == "XrStateFrame":
                    frame = json.loads(payload)
                    rows.append({"receipt_monotonic_ns": receipt, "frame": frame})
                    if len(rows) % 500 == 0:
                        print(json.dumps({"connection": number, "frames": len(rows),
                                          "last_frame_id": frame["frame_id"]}), flush=True)
                sdk.sendall(wire)
                pending = read_command(headset)
        except (EOFError, OSError):
            pass
        finally:
            for sock in (headset, sdk):
                try: sock.shutdown(socket.SHUT_RDWR)
                except OSError: pass
                sock.close()
            path = args.output / f"raw-{number:02d}.jsonl"
            with path.open("w") as stream:
                for row in rows:
                    stream.write(json.dumps(row, separators=(",", ":")) + "\n")
            print(json.dumps({"connection": number, "saved": str(path), "frames": len(rows)}), flush=True)
    try:
        with socket.socket() as listener:
            listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            listener.bind(("127.0.0.1", args.port))
            listener.listen()
            listener.settimeout(1)
            print(json.dumps({"ready": True, "port": args.port, "streams": config.streams}), flush=True)
            number = 0
            while not stop.is_set():
                try: headset, _ = listener.accept()
                except socket.timeout: continue
                number += 1
                worker = threading.Thread(target=serve, args=(headset, number), daemon=True)
                workers.append(worker)
                worker.start()
    finally:
        for peer in peers:
            try: peer.shutdown(socket.SHUT_RDWR)
            except OSError: pass
        for worker in workers: worker.join(5)
        session.close()


if __name__ == "__main__":
    main()
