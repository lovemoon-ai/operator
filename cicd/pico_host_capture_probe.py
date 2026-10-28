"""Host side of cicd/10_pico_host_capture_rgb.sh.

Declares ``rgb.hevc`` (+ ``head_pose.json``, optionally a ``record`` task),
waits for the headset to report ``rgb.hevc`` active, then walks a
StreamsControl rate schedule (e.g. 4 -> 1 -> 4 Hz) and counts the media per
phase. Exits 0 only when:

* ``rgb.hevc`` becomes active and every phase receives ``rgb_packet``s,
* the whole run is one media session with one ``rgb_csd`` (a rate change
  must not restart camera/encoder), and
* each phase's measured rate (after a settle window) is within
  ``--rate-tolerance`` of the requested rate.

Prints ``phase:`` lines and a final JSON summary.
"""
from __future__ import annotations

import argparse
import collections
import json
import sys
import time

from operator_xr import BridgeConfig, XrSession
from operator_xr.capture import CaptureStream, CaptureStreamsConfig, LocalTask


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--record", action="store_true", help="also declare a local record task")
    ap.add_argument("--max-hz", type=float, default=4.0)
    ap.add_argument("--max-bitrate", type=int, default=4_000_000,
                    help="declared rgb bitrate ceiling; adb-reverse USB cannot carry 24 Mbps at 4 Hz")
    ap.add_argument("--schedule", default="4:8,1:8,4:8", help="hz:seconds,...")
    ap.add_argument("--connect-timeout", type=float, default=90.0)
    ap.add_argument("--settle", type=float, default=1.5, help="seconds ignored after each rate change")
    ap.add_argument("--rate-tolerance", type=float, default=0.25)
    ap.add_argument("--port-base", type=int, default=64900,
                    help="discovery=base, pose=base+1, pose_udp=+2, telemetry=+3, media_up=+5, media_down=+6")
    args = ap.parse_args()

    tasks = (LocalTask(kind="record", container="spatialmp4"),) if args.record else ()
    capture = CaptureStreamsConfig(
        streams=(
            CaptureStream(name="rgb.hevc", max_hz=args.max_hz, eye="stereo",
                          max_bitrate_bps=args.max_bitrate or None),
            CaptureStream(name="head_pose.json"),
        ),
        local_tasks=tasks,
    )
    b = args.port_base
    cfg = BridgeConfig(name="pico-host-capture-probe", capture_streams=capture,
                       discovery_port=b, pose_port=b + 1, pose_udp_port=b + 2, telemetry_port=b + 3,
                       media_up_port=b + 5, media_down_port=b + 6)
    schedule = [(float(h), float(s)) for h, s in (p.split(":") for p in args.schedule.split(","))]
    phases = []
    failures: list[str] = []
    totals: collections.Counter = collections.Counter()
    with XrSession(cfg) as xr:
        deadline = time.time() + args.connect_timeout
        status = None
        while time.time() < deadline:
            status = xr.streams_status()
            if status is not None and status.is_active("rgb.hevc"):
                break
            time.sleep(0.5)
        print("status:", json.dumps(status.to_dict() if status else None), flush=True)
        if status is None or not status.is_active("rgb.hevc"):
            print(json.dumps({"ok": False, "failures": ["rgb.hevc never became active"],
                              "stats": xr.stats().__dict__}, default=str))
            return 2
        if args.record:
            record = status.local_task("record")
            if record is None or record.state != "running":
                failures.append(f"record task not running: {record}")
        frames = xr.capture.frames(timeout=0.1)
        for index, (hz, seconds) in enumerate(schedule):
            if index > 0:
                xr.streams_control({"rgb.hevc": {"hz": hz}})
            counts: collections.Counter = collections.Counter()
            keyframes = 0
            rgb_pts: list[int] = []
            start = time.time()
            settle = args.settle if index > 0 else 0.0
            while time.time() - start < seconds:
                sample = next(frames)
                counts[sample.kind] += 1
                if sample.kind == "rgb_packet":
                    keyframes += int(sample.keyframe)
                    if time.time() - start >= settle:
                        rgb_pts.append(sample.pts_ns)
            totals.update(counts)
            gaps = [round((b2 - a2) / 1e6) for a2, b2 in zip(rgb_pts, rgb_pts[1:])]
            # Median gap: robust to a single startup hiccup.
            rate = 1000.0 / sorted(gaps)[len(gaps) // 2] if gaps else 0.0
            phase = {"requested_hz": hz, "seconds": seconds, "counts": dict(counts),
                     "keyframes": keyframes, "median_rgb_hz": round(rate, 2), "pts_gaps_ms": gaps}
            phases.append(phase)
            print("phase:", json.dumps(phase), flush=True)
            if counts["rgb_packet"] == 0:
                failures.append(f"phase {index} ({hz} Hz): no rgb_packet")
            elif abs(rate - hz) > hz * args.rate_tolerance:
                failures.append(f"phase {index}: median rate {rate:.2f} Hz, requested {hz} Hz")
        if totals["session_start"] != 1 or totals["rgb_csd"] != 1:
            failures.append(
                f"expected one session_start and one rgb_csd (no restart), got "
                f"{totals['session_start']} / {totals['rgb_csd']}")
        final_status = xr.streams_status()
        print(json.dumps({"ok": not failures, "failures": failures, "phases": phases,
                          "final_status": final_status.to_dict() if final_status else None,
                          "stats": xr.stats().__dict__}, default=str))
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())
