#!/usr/bin/env python3
"""Report raw xr_state JSONL cadence. Rows: frame dict, or {frame, receipt_monotonic_ns}.

Feed every decoded TCP XrStateFrame, before a latest-only SDK watch/reader.
Body geometry changes are evidence of motion, not a physical sensor clock.
"""
from __future__ import annotations

import argparse
import json
import math
from pathlib import Path


def percentiles_ms(values: list[int]) -> dict:
    ordered = sorted(value / 1e6 for value in values)
    def at(p: float):
        if not ordered:
            return None
        index = (len(ordered) - 1) * p
        lo, hi = math.floor(index), math.ceil(index)
        return ordered[lo] + (ordered[hi] - ordered[lo]) * (index - lo)
    return {f"p{int(p * 100)}": at(p) for p in (0.05, 0.50, 0.95)}


def body_positions(frame: dict):
    body = frame.get("body")
    if not isinstance(body, dict) or not body.get("active") or not body.get("joints"):
        return None
    positions = {}
    for joint in body["joints"]:
        index = joint.get("joint")
        position = joint.get("pose", {}).get("position")
        if index in positions or not isinstance(index, int) or not isinstance(position, list) or len(position) != 3:
            return None
        if not all(isinstance(v, (int, float)) and math.isfinite(v) for v in position):
            return None
        positions[index] = tuple(position)
    return tuple(sorted(positions.items()))


def report(rows: list[dict]) -> dict:
    frames = [row.get("frame", row) for row in rows]
    source, receipt, body_clock = [], [], []
    gaps = resets = pairs = identical = changed = unknown = 0
    for i, (a, b) in enumerate(zip(frames, frames[1:])):
        sequence_delta = b["frame_id"] - a["frame_id"]
        if sequence_delta <= 0:
            resets += 1
            continue
        gaps += max(0, sequence_delta - 1)
        dt = b["timestamp_ns"] - a["timestamp_ns"]
        if dt > 0:
            source.append(dt)
        x, y = rows[i].get("receipt_monotonic_ns"), rows[i + 1].get("receipt_monotonic_ns")
        if x is not None and y is not None and y >= x:
            receipt.append(y - x)
        # Count geometry only across consecutive packets with the same joint set.
        pa, pb = body_positions(a), body_positions(b)
        if sequence_delta != 1 or pa is None or pb is None or [p[0] for p in pa] != [p[0] for p in pb]:
            unknown += 1
            continue
        pairs += 1
        identical += pa == pb
        changed += pa != pb
        ta, tb = a["body"].get("sample_timestamp_ns"), b["body"].get("sample_timestamp_ns")
        if ta is not None and tb is not None and tb > ta:
            body_clock.append(tb - ta)
    duration = sum(source) / 1e9
    return {
        "frames": len(frames),
        "source_interval_ms": percentiles_ms(source),
        "receipt_interval_ms": percentiles_ms(receipt),
        "source_sample_hz": len(source) / duration if duration else None,
        "missing_frame_ids": gaps,
        "sequence_resets_or_repeats": resets,
        "body_sample_interval_ms": percentiles_ms(body_clock),
        "body_comparable_pairs": pairs,
        "body_unobserved_pairs": unknown,
        "body_identical_position_ratio": identical / pairs if pairs else None,
        "body_position_changed_hz": changed / duration if duration and pairs else None,
        "definitions": "Changes = unequal joint positions across consecutive frame IDs / source duration. "
                       "Predicted-display/sample clocks do not measure native sensor freshness. "
                       "Gaps can originate in transport or latest-only readers; use raw TCP capture.",
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("jsonl", type=Path)
    args = parser.parse_args()
    rows = [json.loads(line) for line in args.jsonl.read_text().splitlines() if line.strip()]
    print(json.dumps(report(rows), indent=2))


if __name__ == "__main__":
    main()
