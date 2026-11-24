"""Acceptance-host process behavior; no headset is simulated or required."""
from __future__ import annotations

import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

import pytest

pytest.importorskip("operator_xr._native")
pytestmark = pytest.mark.loopback
PYTHON_ROOT = Path(__file__).resolve().parents[1]
EXAMPLE = PYTHON_ROOT / "examples" / "bare_hand_ops_live.py"


@pytest.mark.parametrize("auto", [True, False], ids=["auto-keeps-waiting", "interactive-exits"])
def test_stdin_eof(auto: bool, tmp_path: Path) -> None:
    log = tmp_path / "events.jsonl"
    command = [sys.executable, str(EXAMPLE), "--log", str(log)]
    if auto:
        command.append("--auto")
    env = dict(os.environ)
    env["PYTHONPATH"] = str(PYTHON_ROOT) + os.pathsep + env.get("PYTHONPATH", "")
    with subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, env=env) as process:
        try:
            if auto:
                deadline = time.monotonic() + 5.0
                while time.monotonic() < deadline:
                    if process.poll() is not None or (log.exists() and '"event": "connection"' in log.read_text()):
                        break
                    time.sleep(0.02)
                # Give EOF processing several loop iterations after startup.
                time.sleep(0.15)
                assert process.poll() is None, process.stdout.read()
                events = [json.loads(line)["event"] for line in log.read_text().splitlines()]
                assert "connection" in events
                assert "stop" not in events
                process.send_signal(signal.SIGINT)
            output, _ = process.communicate(timeout=5.0)
            assert process.returncode == 0, output
            events = [json.loads(line)["event"] for line in log.read_text().splitlines()]
            assert events[0] == "start"
            assert events[-1] == "stop"
        finally:
            if process.poll() is None:
                process.kill()
                process.wait(timeout=5.0)
