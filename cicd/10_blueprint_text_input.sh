#!/usr/bin/env bash
# Blueprint text_input round trip on a real headset: a live operator_xr host
# publishes a text_input row, the headset types and submits through the
# system-menu editor, and the host echoes the accepted text back.
# PYTHON=/path/to/python bash cicd/10_blueprint_text_input.sh \
#   --serial SERIAL [--platform pico|quest] [--skip-build]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SERIAL=""
PLATFORM=pico
SKIP_BUILD=()
while [[ $# -gt 0 ]]; do
    case "$1" in
        --serial) SERIAL="$2"; shift 2 ;;
        --platform) PLATFORM="$2"; shift 2 ;;
        --skip-build) SKIP_BUILD=(--skip-build); shift ;;
        *) echo "Unknown argument: $1" >&2; exit 2 ;;
    esac
done
[[ -n "$SERIAL" ]] || { echo "--serial is required" >&2; exit 2; }
PYTHON="${PYTHON:-python3}"
TEST_DIR="$(mktemp -d -t operator-text-input.XXXXXX)"
PORT="$("$PYTHON" -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')"
CONFIG_REMOTE=/sdcard/Android/data/com.lovemoon.operator/files/text_input_host.json
REVERSE_CREATED=0
HOST_RUNNING=0
PYTHONPATH="$ROOT/python${PYTHONPATH:+:$PYTHONPATH}" "$PYTHON" "$ROOT/cicd/serve_text_input_host.py" \
    --port "$PORT" --result "$TEST_DIR/result.json" > "$TEST_DIR/host.log" 2>&1 &
HOST_PID=$!
HOST_RUNNING=1
cleanup() {
    if [[ "$REVERSE_CREATED" -eq 1 ]]; then adb -s "$SERIAL" reverse --remove "tcp:$PORT" >/dev/null 2>&1 || true; fi
    adb -s "$SERIAL" shell rm -f "$CONFIG_REMOTE" >/dev/null 2>&1 || true
    # Never `kill 0`: that would signal this whole process group.
    if [[ "$HOST_RUNNING" -eq 1 ]]; then
        kill "$HOST_PID" 2>/dev/null || true
        wait "$HOST_PID" 2>/dev/null || true
    fi
    echo "text_input diagnostics: $TEST_DIR"
}
trap cleanup EXIT
for _attempt in $(seq 1 30); do
    grep -q "listening" "$TEST_DIR/host.log" 2>/dev/null && break
    kill -0 "$HOST_PID" 2>/dev/null || { cat "$TEST_DIR/host.log"; exit 1; }
    sleep 1
done
adb -s "$SERIAL" reverse --no-rebind "tcp:$PORT" "tcp:$PORT"
REVERSE_CREATED=1
echo "{\"port\": $PORT}" > "$TEST_DIR/config.json"
adb -s "$SERIAL" push "$TEST_DIR/config.json" "$CONFIG_REMOTE"
bash "$ROOT/cicd/xr_module_harness.sh" --platform "$PLATFORM" --serial "$SERIAL" \
    --suite blueprint.text_input.host --timeout 180 "${SKIP_BUILD[@]}"
HOST_RC=0
wait "$HOST_PID" || HOST_RC=$?
HOST_RUNNING=0
cat "$TEST_DIR/host.log"
cat "$TEST_DIR/result.json"; echo
exit "$HOST_RC"
