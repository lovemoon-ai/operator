#!/usr/bin/env python3
"""Live host for teleop.status_live_host on a real Quest/PICO.

Uses the public SDK and records actual headset frame IDs/timestamps. No
synthetic tracking or robot commands are configured. --with-video adds an
actual FFmpeg H.264 stream to the second host for teleop.status_live_video. The measured
host loop rate is business data, independently of the headset/video rate.
Run with the headset test harness, forwarding both pose ports with adb reverse.
"""
from __future__ import annotations

import argparse
import http.server
import json
import os
import shutil
import signal
from pathlib import Path
import threading
import time

from operator_xr import Blueprint, BlueprintComponent, BridgeConfig, VideoFeedConfig, XrSession


def video_command(size: tuple[int, int] = (640, 360)) -> tuple[str, ...]:
    ffmpeg = shutil.which("ffmpeg")
    if ffmpeg is None:
        raise RuntimeError("--with-video requires ffmpeg on the host")
    return (ffmpeg, "-nostdin", "-hide_banner", "-loglevel", "error", "-re",
        "-f", "lavfi", "-i", f"testsrc2=size={size[0]}x{size[1]}:rate=15", "-an",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-preset", "ultrafast",
        "-tune", "zerolatency", "-g", "15", "-bf", "0",
        "-x264-params", "aud=1:repeat-headers=1",
        "-metadata", f"title=operator-status-live-{os.getpid()}", "-f", "h264", "-")


class VideoControl:
    """Pause/resume only this helper's exact FFmpeg child via a Linux pidfd."""

    def __init__(self, command: tuple[str, ...]) -> None:
        self.command = command

    def send(self, action: str) -> int:
        wanted = {"pause": signal.SIGSTOP, "resume": signal.SIGCONT}[action]
        # Tokio may spawn on any of this process's worker threads. Do not
        # inspect/signal unrelated system processes or discover by name alone.
        children = set()
        for entry in Path("/proc/self/task").glob("*/children"):
            try:
                children.update(map(int, entry.read_text().split()))
            except FileNotFoundError:
                pass
        for pid in children:
            try:
                with (Path("/proc") / str(pid) / "cmdline").open("rb") as stream:
                    actual = tuple(part.decode() for part in stream.read().split(b"\0") if part)
                if actual != self.command:
                    continue
                handle = os.pidfd_open(pid)
                try:
                    # Revalidate ownership after pinning the process handle.
                    fields = (Path("/proc") / str(pid) / "status").read_text().splitlines()
                    if f"PPid:\t{os.getpid()}" not in fields:
                        continue
                    signal.pidfd_send_signal(handle, wanted)
                    print(json.dumps({"video_control": action, "child_pid": pid}), flush=True)
                    return pid
                finally:
                    os.close(handle)
            except ProcessLookupError:
                continue
            except FileNotFoundError:
                continue
        raise RuntimeError("the owned FFmpeg source is not running")


def control_server(port: int, control: VideoControl) -> http.server.ThreadingHTTPServer:
    class Handler(http.server.BaseHTTPRequestHandler):
        def do_POST(self) -> None:
            action = self.path.lstrip("/")
            if action not in ("pause", "resume"):
                self.send_error(404)
                return
            try:
                body = json.dumps({"action": action, "child_pid": control.send(action)}).encode()
                self.send_response(200)
            except (OSError, RuntimeError) as exc:
                body = json.dumps({"error": str(exc)}).encode()
                self.send_response(503)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *_args) -> None:
            pass

    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def serve(port: int, output: Path, second: bool, stop: threading.Event,
          command: tuple[str, ...] = (), size: tuple[int, int] = (640, 360)) -> None:
    config = BridgeConfig(name=f"status-live-{port}", pose_port=port,
        discovery_port=port + 3, pose_udp_port=port + 1, telemetry_port=port + 2,
        streams=("head", "controllers"),
        video_feeds=() if not command else (VideoFeedConfig(name="status-live-video",
            tcp_port=port + 4, command=command, width=size[0], height=size[1], fps=15),))
    recording = None
    rows = 0
    last_frame = 0
    started = None
    finished = False
    error = ""
    cleared = False
    tick_count = 0
    rate_start = time.monotonic()
    rate = None
    last_publish = 0.0
    period = 1.0 / (50.0 if second else 72.0)
    record_path = output / f"headset-{port}.jsonl"
    with XrSession(config) as session:
        session.blueprint.set_blueprint(Blueprint(blueprint_id=f"status.live.{port}",
            components=(BlueprintComponent.video_panel(
                visible_binding="show", status_state_binding="state",
                status_text_binding="text", system_performance_text_binding="perf"),)))
        while not stop.is_set():
            tick_started = time.monotonic()
            if session.stats().connected and started is None:
                recording = record_path.open("w", encoding="utf-8")
                started = tick_started
                rate_start = tick_started
            if started is not None:
                elapsed = tick_started - started
                frame = session.latest()
                if frame is not None and frame.frame_id != last_frame and not finished:
                    last_frame = frame.frame_id
                    recording.write(json.dumps({"frame_id": frame.frame_id,
                        "timestamp_ns": frame.timestamp_ns,
                        "head_valid": frame.head is not None and frame.head.valid}) + "\n")
                    rows += 1
                if second or elapsed < 6.0:
                    state, text = "recording", f"REC {rows} real XR frames"
                elif elapsed < 9.0:
                    if not finished:
                        recording.flush()
                        os.fsync(recording.fileno())
                        recording.close()
                        finished = True
                    state, text = "finishing", f"Checking {rows} recorded frames"
                elif elapsed < 12.0:
                    with record_path.open(encoding="utf-8") as recorded:
                        actual_rows = sum(1 for _ in recorded)
                    assert actual_rows == rows, (actual_rows, rows)
                    state, text = "finished", f"Saved {actual_rows} real XR frames"
                elif elapsed < 15.0:
                    if not error:
                        try:
                            recording.write("must fail after close")
                        except ValueError as exc:
                            error = str(exc)
                    assert error
                    state, text = "error", f"Writer error: {error}"
                elif elapsed < 18.0:
                    if not cleared:
                        session.blueprint.clear()
                        cleared = True
                        print(json.dumps({"port": port, "phase": "cleared"}), flush=True)
                    time.sleep(period)
                    continue
                else:
                    print(json.dumps({"port": port, "phase": "disconnect", "rows": rows}), flush=True)
                    break
                tick_count += 1
                if tick_started - rate_start >= 0.5:
                    rate = tick_count / (tick_started - rate_start)
                    tick_count, rate_start = 0, tick_started
                if tick_started - last_publish >= 0.35:
                    values = {"show": bool(command), "state": state, "text": text,
                        "perf": "" if rate is None else f"Host loop {rate:.1f} Hz"}
                    seq = session.blueprint.update(values)
                    print(json.dumps({"port": port, "sequence": seq, "values": values}), flush=True)
                    last_publish = tick_started
            stop.wait(max(0.0, period - (time.monotonic() - tick_started)))
    if recording is not None and not recording.closed:
        recording.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=34801)
    parser.add_argument("--second-port", type=int, default=34811)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--duration", type=float, default=120.0)
    parser.add_argument("--with-video", action="store_true",
        help="give the second host a real FFmpeg H.264 feed at second-port+4; "
             "loopback pause/resume control is at second-port+5 (Linux only)")
    parser.add_argument("--video-size", choices=("640x360", "1280x720"), default="640x360",
        help="1280x720 matches the pinned manual-video endpoint configuration")
    args = parser.parse_args()
    size = tuple(map(int, args.video_size.split("x")))
    args.output.mkdir(parents=True, exist_ok=True)
    stop = threading.Event()
    command = video_command(size) if args.with_video else ()
    control = VideoControl(command) if command else None
    server = control_server(args.second_port + 5, control) if control else None
    errors = []
    def run(port: int, second: bool) -> None:
        try:
            serve(port, args.output, second, stop, command if second else (), size)
        except BaseException as exc:
            errors.append(exc)
            stop.set()
            raise
    threads = [threading.Thread(target=run, args=(args.port, False)),
        threading.Thread(target=run, args=(args.second_port, True))]
    for thread in threads:
        thread.start()
    try:
        stop.wait(args.duration)
    except KeyboardInterrupt:
        pass
    finally:
        if control is not None:
            try:
                control.send("resume")
            except (OSError, RuntimeError):
                pass
        stop.set()
        if server is not None:
            server.shutdown()
            server.server_close()
        for thread in threads:
            thread.join()
    if errors:
        raise errors[0]


if __name__ == "__main__":
    main()
