#!/usr/bin/env python3
"""Live host for teleop.status_live_host on a real Quest/PICO.

Uses the public SDK and records actual headset frame IDs/timestamps. No
synthetic tracking, robot commands, or video feed is configured. The measured
host loop rate is business data, independently of the headset/video rate.
Run with the headset test harness, forwarding both pose ports with adb reverse.
"""
from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import threading
import time

from operator_xr import Blueprint, BlueprintComponent, BridgeConfig, XrSession


def serve(port: int, output: Path, second: bool, stop: threading.Event) -> None:
    config = BridgeConfig(name=f"status-live-{port}", pose_port=port,
        discovery_port=port + 3, pose_udp_port=port + 1, telemetry_port=port + 2,
        streams=("head", "controllers"))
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
                    actual_rows = sum(1 for _ in record_path.open(encoding="utf-8"))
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
                    values = {"show": False, "state": state, "text": text,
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
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    stop = threading.Event()
    errors = []
    def run(port: int, second: bool) -> None:
        try:
            serve(port, args.output, second, stop)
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
        stop.set()
        for thread in threads:
            thread.join()
    if errors:
        raise errors[0]


if __name__ == "__main__":
    main()
