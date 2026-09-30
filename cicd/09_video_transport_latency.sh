#!/usr/bin/env bash
# Measure Operator timed-video latency on a real headset, TCP vs UDP.
#
#   ffmpeg testsrc2 -> libx264 Annex-B on stdout (xr-bridge command feed)
#       -> xr-bridge --video-only (TCP :12345, optional UDP :12345)
#       -> headset over Wi-Fi (direct-connect launch extras, no adb reverse)
#       -> MediaCodec -> LiveVideoView texture
#
# LiveVideoView logs one `[LiveVideo] latency window:` line per second.
# `bridge_to_frame` is the xr-bridge send stamp -> decoded frame uploaded for
# display on the headset (clock-sync corrected): network, kernel/socket
# buffering and retransmission, reassembly, GDScript parse, decoder queue and
# decode. `rx_to_frame` is the headset-local part (receive -> frame). Their
# difference is the transport share.
#
# One run per transport; each run launches the app fresh so the decoder and
# transport start clean. UDP is never reachable through `adb reverse`, so the
# headset must be on the same Wi-Fi as this host.
#
# Usage:
#   bash cicd/09_video_transport_latency.sh --serial SERIAL
#   bash cicd/09_video_transport_latency.sh --transports "tcp udp" --duration 40
#   bash cicd/09_video_transport_latency.sh --bitrate 12M --gop 60
#   bash cicd/09_video_transport_latency.sh --transports auto   # fallback check
#
# Shared-device rule: wrap the whole invocation in
#   flock /tmp/operator-device.lock bash cicd/09_video_transport_latency.sh ...
#
# Options:
#   --serial S        adb serial (default: the only attached device)
#   --host-ip IP      address the headset should dial (default: route to the
#                     headset's wlan0 address)
#   --transports L    space-separated list of tcp|udp|auto (default "tcp udp")
#   --pose-port P     bridge ctrl port (default 63901); pose-UDP, telemetry and
#                     discovery use P+1, P+2 and P-1. Pick another base when a
#                     different host already owns the Operator defaults.
#   --video-port P    feed TCP port (default 12345)
#   --udp-port P      UDP port advertised for udp/auto runs (default: the
#                     video port; use an unused port to exercise auto fallback)
#   --duration S      measurement seconds per transport (default 30)
#   --warmup S        seconds discarded after first decoded frame (default 5)
#   --bitrate B       x264 bitrate (default 4M)
#   --gop N           keyframe interval in frames (default 30)
#   --size WxH        default 1280x720
#   --fps N           default 30
#   --skip-build      use existing rust/target/release/xr-bridge
#   --bridge PATH     use this xr-bridge binary (implies --skip-build)
#   --out DIR         log directory (default /tmp/operator-video-latency-<ts>)
#   --no-keep-awake   do not hold the headset awake (by default the proximity
#                     sensor is overridden and KEYCODE_WAKEUP is sent every 3 s
#                     because an unworn PICO sleeps ~5 s after launch)

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG="com.lovemoon.operator"
ACT="com.godot.game.GodotApp"
ADB="${ADB:-adb}"
SERIAL="${ADB_SERIAL:-}"
HOST_IP=""
TRANSPORTS="tcp udp"
POSE_PORT=63901
VIDEO_PORT=12345
UDP_PORT=""
DURATION=30
WARMUP=5
BITRATE=4M
GOP=30
SIZE=1280x720
FPS=30
SKIP_BUILD=0
KEEP_AWAKE=1
XB=""
OUT="/tmp/operator-video-latency-$(date +%Y%m%d-%H%M%S)"

while (("$#")); do
    case "$1" in
    --serial) SERIAL="$2"; shift 2 ;;
    --host-ip) HOST_IP="$2"; shift 2 ;;
    --transports) TRANSPORTS="$2"; shift 2 ;;
    --udp-port) UDP_PORT="$2"; shift 2 ;;
    --pose-port) POSE_PORT="$2"; shift 2 ;;
    --video-port) VIDEO_PORT="$2"; shift 2 ;;
    --duration) DURATION="$2"; shift 2 ;;
    --warmup) WARMUP="$2"; shift 2 ;;
    --bitrate) BITRATE="$2"; shift 2 ;;
    --gop) GOP="$2"; shift 2 ;;
    --size) SIZE="$2"; shift 2 ;;
    --fps) FPS="$2"; shift 2 ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    --bridge) XB="$2"; SKIP_BUILD=1; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --no-keep-awake) KEEP_AWAKE=0; shift ;;
    -h | --help) sed -n '2,45p' "${BASH_SOURCE[0]}" | sed 's/^# \?//'; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
    esac
done

UDP_PORT="${UDP_PORT:-$VIDEO_PORT}"
for tool in ffmpeg "$ADB" python3; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
if [ -z "$SERIAL" ]; then
    SERIAL=$("$ADB" devices | awk 'NR>1 && $2=="device" {print $1}' | head -1)
fi
[ -n "$SERIAL" ] || { echo "no adb device" >&2; exit 1; }
adb_() { "$ADB" -s "$SERIAL" "$@"; }

DEVICE_IP=$(adb_ shell ip -4 addr show wlan0 2>/dev/null | awk '/inet /{print $2}' | cut -d/ -f1 | head -1 | tr -d '\r')
[ -n "$DEVICE_IP" ] || { echo "headset has no wlan0 IPv4; UDP needs Wi-Fi" >&2; exit 1; }
if [ -z "$HOST_IP" ]; then
    HOST_IP=$(ip -4 route get "$DEVICE_IP" | sed -n 's/.* src \([0-9.]*\).*/\1/p' | head -1)
fi
[ -n "$HOST_IP" ] || { echo "cannot determine host IP toward $DEVICE_IP" >&2; exit 1; }

mkdir -p "$OUT"
echo "serial=$SERIAL device_ip=$DEVICE_IP host_ip=$HOST_IP out=$OUT"
echo "source: testsrc2 $SIZE@$FPS x264 ultrafast/zerolatency bitrate=$BITRATE gop=$GOP"

if [ "$SKIP_BUILD" = "0" ]; then
    (cd "$ROOT/rust" && cargo build --release -p xr-bridge --quiet)
fi
XB="${XB:-$ROOT/rust/target/release/xr-bridge}"
[ -x "$XB" ] || { echo "missing $XB" >&2; exit 1; }

PID_BRIDGE=""
PID_AWAKE=""
if [ "$KEEP_AWAKE" = "1" ]; then
    adb_ shell setprop pvr.factorytest.never.sleep 1 >/dev/null 2>&1 || true
    adb_ shell svc power stayon true >/dev/null 2>&1 || true
    adb_ shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
    ( while true; do adb_ shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1; sleep 3; done ) &
    PID_AWAKE=$!
fi
cleanup() {
    [ -n "$PID_BRIDGE" ] && kill "$PID_BRIDGE" 2>/dev/null || true
    if [ -n "$PID_AWAKE" ]; then
        kill "$PID_AWAKE" 2>/dev/null || true
        adb_ shell setprop pvr.factorytest.never.sleep 0 >/dev/null 2>&1 || true
        adb_ shell svc power stayon false >/dev/null 2>&1 || true
    fi
    pkill -f "xr-bridge --video-only --config $OUT/" 2>/dev/null || true
    adb_ shell am force-stop "$PKG" >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

W=${SIZE%x*}
H=${SIZE#*x}
FFMPEG_CMD=(ffmpeg -hide_banner -loglevel error -nostats -re
    -f lavfi -i "testsrc2=size=${SIZE}:rate=${FPS}"
    -an -c:v libx264 -preset ultrafast -tune zerolatency -profile:v baseline -bf 0
    -g "$GOP" -keyint_min "$GOP" -sc_threshold 0
    -b:v "$BITRATE" -maxrate "$BITRATE" -bufsize "$BITRATE"
    -x264-params repeat-headers=1 -pix_fmt yuv420p -f h264 pipe:1)

run_one() {
    local transport="$1"
    local cfg="$OUT/bridge_${transport}.yaml"
    local blog="$OUT/xr-bridge_${transport}.log"
    local dlog="$OUT/logcat_${transport}.txt"
    local udp_line=""
    if [ "$transport" != "tcp" ]; then
        udp_line="        udp_port: $UDP_PORT"
    fi
    {
        echo "adapter_link:"
        echo "  endpoint: \"tcp:127.0.0.1:63910\""
        echo "bridge:"
        echo "  name: \"video-latency-$transport\""
        echo "  pose_port: $POSE_PORT"
        echo "  video_port: $VIDEO_PORT"
        echo "  discovery_port: $((POSE_PORT - 1))"
        echo "  pose_udp_port: $((POSE_PORT + 1))"
        echo "  telemetry_port: $((POSE_PORT + 2))"
        echo "  video:"
        echo "    feeds:"
        echo "      - name: latency"
        echo "        command:"
        local part
        for part in "${FFMPEG_CMD[@]}"; do
            printf '          - "%s"\n' "$part"
        done
        echo "        tcp_port: $VIDEO_PORT"
        [ -n "$udp_line" ] && echo "$udp_line"
        echo "        transport: $transport"
        echo "        width: $W"
        echo "        height: $H"
        echo "        fps: $FPS"
    } > "$cfg"

    echo
    echo "=== transport=$transport ==="
    adb_ shell am force-stop "$PKG" >/dev/null 2>&1 || true
    # Direct Wi-Fi only: stale reverse mappings would mask the transport.
    adb_ reverse --remove "tcp:$VIDEO_PORT" >/dev/null 2>&1 || true
    RUST_LOG=info "$XB" --video-only --config "$cfg" > "$blog" 2>&1 &
    PID_BRIDGE=$!
    sleep 2
    kill -0 "$PID_BRIDGE" 2>/dev/null || { echo "xr-bridge died"; tail -20 "$blog"; return 1; }

    adb_ shell cat /proc/net/snmp > "$OUT/snmp_${transport}_before.txt" 2>/dev/null || true
    adb_ logcat -c
    adb_ shell am start -n "$PKG/$ACT" \
        --es operator.mode teleop \
        --es operator.teleop.host "$HOST_IP" \
        --es operator.teleop.port "$POSE_PORT" \
        --es operator.teleop.protocol operator \
        --es operator.teleop.show_video_panel true >/dev/null
    # Not via adb_(): $! must be the adb process itself so kill stops it.
    "$ADB" -s "$SERIAL" logcat -v epoch > "$dlog" 2>&1 &
    local pid_logcat=$!

    # Wait for first decoded frame, then warm up, then measure.
    local deadline=$(( $(date +%s) + 30 ))
    while [ "$(date +%s)" -lt "$deadline" ]; do
        grep -q "latency window:" "$dlog" 2>/dev/null && break
        sleep 1
    done
    if ! grep -q "latency window:" "$dlog"; then
        echo "no decoded video within 30s"
    fi
    sleep "$WARMUP"
    # logcat -v epoch stamps use the headset clock, so take the window start
    # from the headset too.
    local start_epoch
    start_epoch=$(adb_ shell date +%s | tr -d '\r')
    sleep "$DURATION"
    kill "$pid_logcat" 2>/dev/null || true
    wait "$pid_logcat" 2>/dev/null || true
    adb_ shell cat /proc/net/snmp > "$OUT/snmp_${transport}_after.txt" 2>/dev/null || true
    kill "$PID_BRIDGE" 2>/dev/null || true
    wait "$PID_BRIDGE" 2>/dev/null || true
    PID_BRIDGE=""
    adb_ shell am force-stop "$PKG" >/dev/null 2>&1 || true

    python3 - "$transport" "$dlog" "$blog" "$start_epoch" "$OUT" <<'PY'
import re, sys
transport, dlog, blog, start = sys.argv[1], sys.argv[2], sys.argv[3], float(sys.argv[4])
out_dir = sys.argv[5]
def udp_counters(path):
    try:
        lines = [l.split() for l in open(path) if l.startswith("Udp:")]
        return dict(zip(lines[0][1:], map(int, lines[1][1:])))
    except Exception:
        return {}
before = udp_counters(f"{out_dir}/snmp_{transport}_before.txt")
after = udp_counters(f"{out_dir}/snmp_{transport}_after.txt")
udp_delta = {k: after[k] - before.get(k, 0) for k in ("InDatagrams", "InErrors", "RcvbufErrors") if k in after}
stat = r"avg=([\d.]+) p50=([\d.]+) p95=([\d.]+) max=([\d.]+) n=(\d+)"
win = re.compile(r"^\s*(\d+\.\d+).*latency window: rx_to_frame (?:" + stat + r"|n=0) bridge_to_frame (?:"
                 + stat + r"|n=0) transport_drops=(-?\d+)")
pipe = re.compile(r"^\s*(\d+\.\d+).*\[LiveVideo\] pipeline: rx=([\d.]+) dec=([\d.]+) up=([\d.]+)")
rows, fps, active = [], [], set()
for line in open(dlog, errors="replace"):
    if "Connecting video stream (" in line:
        active.add(line.split("Connecting video stream (")[1].split(")")[0])
    m = win.search(line)
    if m and float(m.group(1)) >= start:
        g = m.groups()
        rows.append({
            "rx": [float(x) for x in g[1:5]] + [int(g[5])] if g[1] else None,
            "br": [float(x) for x in g[6:10]] + [int(g[10])] if g[6] else None,
            "drops": int(g[11]),
        })
    m = pipe.search(line)
    if m and float(m.group(1)) >= start:
        fps.append((float(m.group(2)), float(m.group(4))))
lags = sum(1 for l in open(blog, errors="replace")
           if "lagged" in l or "fell behind" in l or "write blocked" in l)
if not rows:
    print(f"RESULT transport={transport} windows=0 (no latency samples) bridge_backpressure_events={lags}")
    print(f"  headset_udp_counters_delta={udp_delta}")
    sys.exit(0)
def summary(key):
    w = [r[key] for r in rows if r[key]]
    n = sum(x[4] for x in w)
    if not n:
        return "n=0"
    mean = sum(x[0] * x[4] for x in w) / n
    p50s = sorted(x[1] for x in w)
    p95s = sorted(x[2] for x in w)
    return (f"mean={mean:.1f} p50(med)={p50s[len(p50s)//2]:.1f} "
            f"p95(med)={p95s[len(p95s)//2]:.1f} p95(worst)={p95s[-1]:.1f} "
            f"max={max(x[3] for x in w):.1f} n={n}")
drops = [r["drops"] for r in rows if r["drops"] >= 0]
drop_delta = (drops[-1] - drops[0]) if drops else -1
rx = sum(f[0] for f in fps) / len(fps) if fps else float("nan")
up = sum(f[1] for f in fps) / len(fps) if fps else float("nan")
print(f"RESULT transport={transport} active={','.join(sorted(active)) or '?'} windows={len(rows)}")
print(f"  bridge_to_frame_ms {summary('br')}")
print(f"  rx_to_frame_ms     {summary('rx')}")
print(f"  rx_fps={rx:.1f} frame_fps={up:.1f} transport_drops_during_window={drop_delta} "
      f"bridge_backpressure_events={lags}")
print(f"  headset_udp_counters_delta={udp_delta}")
PY
}

for t in $TRANSPORTS; do
    run_one "$t" | tee -a "$OUT/summary.txt"
done
echo
cat "$OUT/summary.txt"
