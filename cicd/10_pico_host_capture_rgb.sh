#!/usr/bin/env bash
# PICO host-declared capture device test: RGB over media_up, push-only and
# record+push, and StreamsControl rate changes without a camera restart.
#
#   host (this machine)                         PICO headset (USB, adb reverse)
#   cicd/pico_host_capture_probe.py  <--------  teleop mode, direct connect to
#     XrSession + capture_streams                127.0.0.1:<pose port>, host
#     StreamsControl 4 -> 1 -> 4 Hz              capture prompt answered by the
#                                                test-harness intent extra
#
# Needs the test-harness APK (make -C xr build-pico-test): only it honors
# operator_test_host_capture_decision. The whole run holds the shared device
# lock; adb is started before taking it so an adb server spawned here never
# inherits (and keeps) the lock.
#
# Usage:
#   bash cicd/10_pico_host_capture_rgb.sh                      # push, then record
#   bash cicd/10_pico_host_capture_rgb.sh --mode push --schedule 4:8,1:8,4:8
#   bash cicd/10_pico_host_capture_rgb.sh --skip-install --serial <serial>
#
# Options: --mode push|record|both (default both), --schedule hz:s,...,
#   --serial, --apk, --skip-install, --max-bitrate bps, --port-base N,
#   --allow-uninstall (only if install -r is refused for a newer versionCode
#   or another signature: uninstall once, wiping app data, and retry; off by
#   default), --stop-package <pkg> (force-stop an app that holds the
#   foreground; PICO refuses to launch over it).
#   Artifacts: tests/logs/pico-host-capture-*/ (actions.log records installs
#   and any uninstall).
#
# Nobody wears the headset in CI: the proximity sensor puts it to sleep
# roughly every 10-15 s, which stops the camera ("no frames for 2 seconds").
# Keep each run short (the default schedule is 24 s, of which the first
# seconds are the most reliable) or cover the sensor / wear the headset.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG=com.lovemoon.operator
ACT=com.godot.game.GodotApp
MODE=both
SCHEDULE=4:8,1:8,4:8
SERIAL="${ADB_SERIAL:-}"
APK="$ROOT/xr/build/pico_test/Operator.apk"
SKIP_INSTALL=0
ALLOW_UNINSTALL=0
MAX_BITRATE=4000000
PORT_BASE=64900
STOP_PACKAGES=()
# Any interpreter with the built operator_xr native extension (pip install -e
# ./python in some checkout); the probe does not import from this tree.
PYTHON="${PYTHON:-$ROOT/python/.venv/bin/python}"
LOCK=/tmp/operator-device.lock

ORIG_ARGS=("$@")
while [ $# -gt 0 ]; do
  case "$1" in
    --mode) MODE="$2"; shift 2 ;;
    --schedule) SCHEDULE="$2"; shift 2 ;;
    --serial) SERIAL="$2"; shift 2 ;;
    --apk) APK="$2"; shift 2 ;;
    --skip-install) SKIP_INSTALL=1; shift ;;
    --allow-uninstall) ALLOW_UNINSTALL=1; shift ;;
    --max-bitrate) MAX_BITRATE="$2"; shift 2 ;;
    --port-base) PORT_BASE="$2"; shift 2 ;;
    --stop-package) STOP_PACKAGES+=("$2"); shift 2 ;;
    -h|--help) sed -n '2,36p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

adb start-server >/dev/null 2>&1 </dev/null
# Hold the shared device lock for install + test. flock -o keeps the lock
# fd out of every child (adb server, logcat, probe), so nothing started here
# can keep holding it after this run ends.
if [ -z "${PICO_HOST_CAPTURE_LOCKED:-}" ]; then
  echo "waiting for $LOCK ..."
  exec env PICO_HOST_CAPTURE_LOCKED=1 flock -o "$LOCK" bash "$0" "${ORIG_ARGS[@]}"
fi
if [ -z "$SERIAL" ]; then
  SERIAL=$(adb devices | awk 'NR > 1 && $2 == "device" {print $1}' | head -1)
fi
[ -n "$SERIAL" ] || { echo "no adb device" >&2; exit 2; }
(cd /tmp && "$PYTHON" -c "import operator_xr.session as s; assert s._NativeSession") 2>/dev/null \
  || { echo "operator_xr native extension missing for $PYTHON (pip install -e ./python)" >&2; exit 2; }

OUT="$ROOT/tests/logs/pico-host-capture-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
A() { adb -s "$SERIAL" "$@"; }

run_one() {
  local mode="$1" dir="$OUT/$1" rec="" rc
  mkdir -p "$dir"
  [ "$mode" = record ] && rec="--record"
  A shell am force-stop "$PKG"
  for p in "${STOP_PACKAGES[@]}"; do A shell am force-stop "$p"; done
  for port in $((PORT_BASE + 1)) $((PORT_BASE + 3)) $((PORT_BASE + 5)) $((PORT_BASE + 6)); do
    A reverse "tcp:$port" "tcp:$port" >/dev/null
  done
  A shell input keyevent KEYCODE_WAKEUP; sleep 2
  A shell wm dismiss-keyguard >/dev/null 2>&1
  A logcat -c
  (cd "$dir" && timeout 180 "$PYTHON" "$ROOT/cicd/pico_host_capture_probe.py" $rec \
      --schedule "$SCHEDULE" --max-bitrate "$MAX_BITRATE" --port-base "$PORT_BASE" > "$dir/probe.log" 2>&1) &
  local probe=$!
  sleep 2
  A logcat -v time > "$dir/logcat.txt" 2>&1 &
  local logcat=$!
  # Keep the unworn headset awake (a wake alone is not user activity).
  ( while kill -0 "$probe" 2>/dev/null; do
      A shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1
      A shell input keyevent KEYCODE_SHIFT_LEFT >/dev/null 2>&1
      sleep 2
    done ) &
  local keepawake=$!
  local start=(shell am start -S -n "$PKG/$ACT" --es operator.mode teleop
    --es operator.teleop.host 127.0.0.1 --es operator.teleop.port "$((PORT_BASE + 1))"
    --es operator.teleop.protocol operator --es operator_test_host_capture_decision allow)
  A "${start[@]}" > "$dir/start.log" 2>&1
  if grep -q "Activity not started" "$dir/start.log"; then
    echo "WARN launch refused (another app holds the foreground?); retrying; see --stop-package" >&2
    A shell input keyevent KEYCODE_WAKEUP; sleep 3
    A "${start[@]}" >> "$dir/start.log" 2>&1
  fi
  wait "$probe"; rc=$?
  kill "$logcat" "$keepawake" 2>/dev/null
  A shell am force-stop "$PKG"
  echo "=== $mode (exit $rc) — $dir"
  grep -E '^(status|phase):' "$dir/probe.log" | cut -c1-400
  tail -1 "$dir/probe.log" | python3 -c 'import json,sys
try: d=json.loads(sys.stdin.read()); print("ok:", d.get("ok"), "failures:", d.get("failures"))
except Exception: print("probe did not finish; see probe.log")'
  grep -a -E 'native RGB outputs|native RGB delivered rate|native camera worker stopped|Failed to start native' \
    "$dir/logcat.txt" | cut -c1-220
  return "$rc"
}

# Runtime permissions an (re)installed APK starts without. Granting them up
# front means no first-run permission dialog can block the unattended run.
grant_permissions() {
  local perm
  for perm in android.permission.CAMERA android.permission.RECORD_AUDIO \
      com.picovr.permission.CAMERA com.picovr.permission.HAND_TRACKING \
      com.picovr.permission.HEAD_TRACKER com.picovr.permission.SPATIAL_DATA \
      com.pico.permission.CAMERA_DATA \
      android.permission.READ_EXTERNAL_STORAGE android.permission.WRITE_EXTERNAL_STORAGE; do
    A shell pm grant "$PKG" "$perm" >/dev/null 2>&1 || true
  done
  for op in MANAGE_EXTERNAL_STORAGE LEGACY_STORAGE CAMERA RECORD_AUDIO; do
    A shell appops set "$PKG" "$op" allow >/dev/null 2>&1 || true
  done
  local missing
  missing=$(A shell dumpsys package "$PKG" | grep -E "android.permission.(CAMERA|RECORD_AUDIO): granted=false" | tr -d "\r")
  [ -z "$missing" ] || echo "WARN not granted: $missing" >&2
  # Close any system dialog a fresh install may have left in front.
  A shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS >/dev/null 2>&1 || true
}

main_locked() {
  if [ "$SKIP_INSTALL" = 0 ]; then
    [ -f "$APK" ] || { echo "APK not found: $APK (make -C xr build-pico-test)" >&2; return 2; }
    local log="$OUT/install.log"
    if ! A install -r --no-incremental "$APK" > "$log" 2>&1; then
      cat "$log" >&2
      if ! grep -q -E "INSTALL_FAILED_VERSION_DOWNGRADE|INSTALL_FAILED_UPDATE_INCOMPATIBLE|signatures do not match" "$log"; then
        return 2
      fi
      if [ "$ALLOW_UNINSTALL" != 1 ]; then
        echo "ERROR: the installed $PKG has a newer versionCode or a different signature." >&2
        echo "       Not uninstalling it (that wipes its data). Rebuild with a higher versionCode," >&2
        echo "       or rerun with --allow-uninstall once the device owner agrees." >&2
        return 2
      fi
      # Only reached when the device holds a conflicting build: uninstall once,
      # then later runs update in place with install -r.
      echo "--allow-uninstall: install -r refused; uninstalling $PKG (app data is lost) and retrying"
      A uninstall "$PKG" > "$OUT/uninstall.log" 2>&1
      echo "UNINSTALLED $PKG on $SERIAL" | tee -a "$OUT/actions.log"
      A install -r --no-incremental "$APK" > "$log" 2>&1 || { cat "$log" >&2; return 2; }
    fi
    echo "installed $APK on $SERIAL" | tee -a "$OUT/actions.log"
  fi
  grant_permissions
  local status=0
  case "$MODE" in
    push) run_one push || status=1 ;;
    record) run_one record || status=1 ;;
    both) run_one push || status=1; run_one record || status=1 ;;
    *) echo "bad --mode $MODE" >&2; return 2 ;;
  esac
  return "$status"
}

main_locked
rc=$?
echo "artifacts: $OUT"
exit "$rc"
