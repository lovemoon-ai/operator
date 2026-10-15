"""Host-only tests for reporting arithmetic, never device acceptance fixtures."""
import importlib.util
from pathlib import Path

import pytest

spec = importlib.util.spec_from_file_location(
    "xr_frame_rate_report", Path(__file__).resolve().parents[2] / "scripts/xr_frame_rate_report.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def frame(index, timestamp, x=0):
    return {"frame_id": index, "timestamp_ns": timestamp,
            "body": {"active": True, "sample_timestamp_ns": timestamp, "joints": [
                {"joint": 0, "pose": {"position": [x, 0, 0]}},
                {"joint": 1, "pose": {"position": [0, 1, 0]}}]}}


@pytest.mark.parametrize("hz", [72, 90, 120])
def test_cadence_and_geometry(hz):
    rows = [{"frame": frame(i, round(i * 1e9 / hz), i // 2),
             "receipt_monotonic_ns": round(i * 1e9 / hz) + 1000} for i in range(101)]
    result = module.report(rows)
    assert result["source_interval_ms"]["p50"] == pytest.approx(1000 / hz, abs=1e-6)
    assert result["receipt_interval_ms"]["p95"] == pytest.approx(1000 / hz, abs=1e-6)
    assert result["body_sample_interval_ms"]["p5"] == pytest.approx(1000 / hz, abs=1e-6)
    assert result["source_sample_hz"] == pytest.approx(hz)
    assert result["body_identical_position_ratio"] == 0.5
    assert result["body_position_changed_hz"] == pytest.approx(hz / 2)
    assert result["missing_frame_ids"] == 0


def test_gaps_and_resets_are_not_geometry_transitions():
    result = module.report([frame(1, 0), frame(3, 20_000_000, 1), frame(1, 0)])
    assert result["missing_frame_ids"] == 1
    assert result["sequence_resets_or_repeats"] == 1
    assert result["body_comparable_pairs"] == 0
    assert result["body_unobserved_pairs"] == 1
    assert result["receipt_interval_ms"]["p50"] is None


def test_missing_body_and_changed_joint_set_are_unknown():
    a, b = frame(1, 0), frame(2, 10_000_000)
    b["body"]["joints"].pop()
    c = frame(3, 20_000_000)
    c["body"] = None
    result = module.report([a, b, c])
    assert result["body_comparable_pairs"] == 0
    assert result["body_unobserved_pairs"] == 2


def test_empty_report_has_no_invented_rates():
    result = module.report([])
    assert result["source_sample_hz"] is None
    assert result["body_identical_position_ratio"] is None
    assert result["source_interval_ms"]["p50"] is None


def test_joint_order_does_not_count_as_motion():
    a, b = frame(1, 0), frame(2, 10_000_000)
    b["body"]["joints"].reverse()
    assert module.report([a, b])["body_identical_position_ratio"] == 1.0
