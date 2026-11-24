# operator_xr

`operator_xr` is the Python-first, in-process entry point for Operator. Python
owns the process; the library owns headset discovery, the XR TCP session, state
framing, and shutdown. It does not launch `xr-bridge` as a subprocess.

```python
from operator_xr import xr_bridge

xr_bridge.start()
frame = xr_bridge.wait_next(timeout=5.0)
if frame:
    # One immutable, atomic frame containing the requested streams.
    right = frame.controllers.right
    print(frame.frame_id, frame.timestamp_ns, right.pose if right else None)
xr_bridge.stop()
```

## Tracking requirements

SDK sessions request `head`, `controllers`, and `hands` by default. Body tracking
and independent motion trackers are **opt-in**, so a controller-only robot does
not require Pico tracker calibration. Configure the actual inputs your consumer
needs; these are sent in the existing `DeviceDescriptor.xr_stream.streams`:

```python
from operator_xr import BridgeConfig, XrSession

with XrSession(BridgeConfig(streams=("head", "controllers", "body"))) as session:
    frame = session.wait_next(timeout=5.0)

# Compatibility API accepts the same configuration:
# xr_bridge.start(streams=("head", "controllers", "body"))
```

Allowed names: `head`, `controllers`, `hands`, `body`, `motion_trackers`.
Requests must be non-empty and have no duplicates. Empty is rejected because
legacy XR treats an empty stream list as **all streams**, not "no tracking".
On Pico, body and independent motion tracking are mutually exclusive; existing
body-priority semantics apply if both are requested. Prefer only the mode needed.

The headset's system settings own tracker setup/confirmation, not Blueprint.
Unready required tracking blocks publication; after setup, explicitly confirm
and press Connect/re-arm. Runtime tracking loss does not automatically resume
control. Optional local body display has separate status and cannot turn a
controller-only robot into a body-tracking consumer. Robot-policy calibration
(for example ABXY in whole-body-control) is separate from tracker calibration.

SDK sessions may also advertise and relay an RTSP or command-produced Annex-B
video feed. The command writes only encoded video bytes to stdout; diagnostics
belong on stderr:

```python
from operator_xr import BridgeConfig, VideoFeedConfig, XrSession

feed = VideoFeedConfig(
    name="simulation_head",
    command=("python3", "produce_h264.py"),
    tcp_port=12345,
    width=2560,
    height=720,
    fps=30,
    stereo=True,
)
with XrSession(BridgeConfig(video_feeds=(feed,))) as session:
    frame = session.wait_next(timeout=5.0)
```

The feed transport remains independent of Blueprint. Declare a
`BlueprintComponent.video_panel` when the robot should control whether the
headset displays the advertised feed. `XrSession.start()` acquires every
configured TCP/UDP video port before reporting success, so an occupied relay
port fails startup instead of advertising an unavailable feed.

`robot_model` also accepts a model asset with an empty `joint_names` list. Such
an asset is a rigid scene object driven entirely by its `base_pose` and
`sample` bindings; articulated robot assets keep their existing joint contract.

Migration: consumers that previously relied on the SDK requesting everything
must explicitly include `body` or `motion_trackers`. `control_loop.run` honors a
retargeter's optional `required_streams` when it creates its own session;
`OperatorRetargeter` declares this from its body/controller source. Supplied
live sessions missing declared requirements are rejected before robot connection.

Pico acceptance (wear the headset with room tracking active): build/install the
current Pico test APK, then run `tests/test_real_headset.py` with `--run-device
--require-device --xr-device pico --adb-serial SERIAL`. It checks default
controller-only streaming and a fresh body request's settings prompt/blocked
publication. Complete the actual tracker setup/confirmation/Connect round trip
manually; the tests never attest calibration on the user's behalf.

## Headset capture streams

Declare the headset media this host wants; the user grants the envelope once
on the headset. Granted streams arrive as OLCP samples on `xr.capture`:

```python
from operator_xr import BridgeConfig, CaptureStream, CaptureStreamsConfig, XrSession

capture = CaptureStreamsConfig(
    streams=(CaptureStream("rgb.hevc", required=True, max_hz=4, eye="left"),),
)
with XrSession(BridgeConfig(capture_streams=capture)) as xr:
    status = xr.streams_status()  # None until the headset answers
    if status is not None and status.is_active("rgb.hevc"):
        xr.streams_control({"rgb.hevc": {"hz": 2}})  # stays inside the envelope
    for sample in xr.capture.frames():  # OLCP samples from successive push sessions
        if sample.kind == "rgb_packet":
            ...
```

A fresh `auth_token` is generated on every `start()` unless configured.
`xr.capture` is `None` without `capture_streams`. An older headset without
`capture_streams_v1` is reported as every stream `denied` / `unsupported`;
`streams_control()` then raises `RuntimeError`. OLCP `pts_ns` and
`XrFrame.timestamp_ns` share the headset timebase:
`operator_xr.live_feed.align_by_timestamp(samples, frames)` pairs them, and
`SessionStartSample.session_start_godot_ticks_us` / `session_start_unix_us`
anchor wall-clock time. Hosted adapters use
`make_descriptor(capture_streams=...)` with `hosted.HostedStreams`.

## Blueprint UI

Any Operator mode can consume a Blueprint without loading source-provided XR
code. The current Outside Robot adapter is the first integration. Version 1
uses only built-in primitives and keeps rendering and hand interaction local to
the headset:

```python
from operator_xr import BlueprintComponent, Blueprint, xr_bridge

session = xr_bridge.start()
session.blueprint.set_blueprint(
    Blueprint(
        blueprint_id="my_robot.default",
        components=(
            BlueprintComponent.status_lamp(
                "connection",
                text="Robot",
                anchor="right_controller",
                state_binding="robot.state",
            ),
            BlueprintComponent.menu_item(
                "hand_control",
                title="Hand control",
                action="toggle_unlock",
                value_binding="hand.unlocked",
                available_binding="hand.available",
                properties={"settings_label": "Hand control menu"},
            ),
            BlueprintComponent.video_panel(
                follow_camera=True,
                properties={"settings_label": "First-person video"},
            ),
            BlueprintComponent.controller_help(),
            BlueprintComponent.control_frame(),
            BlueprintComponent.operation_trajectory(),
        ),
    )
)
session.blueprint.update(
    {
        "robot.state": "active",
        "hand.unlocked": False,
        "hand.available": True,
    }
)

event = session.blueprint.poll_event(timeout=0.1)
if event and event.action == "toggle_unlock":
    session.blueprint.update({"hand.unlocked": bool(event.value)})

session.blueprint.clear()
xr_bridge.stop()
```

Available components include `controller_haptic`, `controller_model`, `hand_model`, `robot_model`, `ground_grid`, `model_lighting`,
`input_binding`, `menu_item`, `menu_select`, `text_input`, `label`, `status_lamp`, legacy `palm_menu` and
`controller_menu`, `fingertip_tactile`, `video_panel`, `controller_help`, `control_frame`, and
`operation_trajectory`; anchors are world, head, either controller, or either palm.
`fingertip_tactile` binds five-element normal, tangential, direction, proximity,
and status arrays for either or both hands; XR places the markers on tracked
fingertips. The final four component types gate XR-owned views. A
`DeviceDescriptor.video_feeds` entry describes video transport, while
`video_panel` alone decides whether that feed is presented. Without a Blueprint,
native Operator Teleop retains its local settings and system connection menu. `user_overridable=True`
lets a headset-side Follow Robot / Show /
Hide preference win over robot state; set a static `settings_label` property
when the component id is not user-friendly.
Blueprints are
structural and should change rarely. `update()` merges the provided keys into a
local value map, then publishes a complete latest-wins snapshot, so a slow
network does not build an unbounded UI backlog or lose unchanged bindings.
This path does not delay the independent XR tracking stream. `clear()` removes
the active UI from connected and future headsets.

`menu_item` contributes to the system-created menu: the same item works through
the left-palm gesture/right-index touch or left Menu/right-controller ray.
The fixed connection/recenter section remains local; robot actions retain the
declaring Blueprint/component identity and return only to the robot. Legacy
`palm_menu`/`controller_menu` declarations contribute items too, never separate
panels. Optional `item_key` merges identical declarations within one Blueprint;
conflicting shared keys are rejected. Disconnect removes the robot's items but
does not remove the system menu. Menu placement is controlled by the headset.
`menu_select` adds a row that opens a choose-one dialog over a bound
`options` string array; Confirm emits the chosen string as the event value.

`text_input` adds a free-text row to the same menu. Selecting it opens an
in-headset editor with a virtual keyboard; Submit emits the row's `action`
with the typed string as `event.value` (empty text is never sent, length is
capped by `max_length`). Trim and validate it on the host, then echo the
accepted text through `value_binding`. Headsets advertise
`blueprint_text_input_v1` in `stats().peer_capabilities`; without it the bridge
withholds the row (and its exclusive state keys) from that peer:

```python
BlueprintComponent.text_input("prompt", title="Prompt", action="prompt.submit",
                              value_binding="prompt.text", placeholder="Type a prompt")
event = blueprint.poll_event(timeout=0.25)
if event is not None and event.action == "prompt.submit":
    blueprint.update({"prompt.text": str(event.value).strip()})
```

Runnable examples:

```bash
# UI-only smoke/demo: rendered components plus XR-owned view gates.
python python/examples/blueprint.py

# Complete custom-robot shape: shared session, control loop, UI state and events.
python python/examples/custom_robot.py
```

`controller_haptic` is a world Node3D without geometry. Use one instance per
side and bind `pulse` to an integer in `[-(2**53-1), 2**53-1]`. The first token
is silent; each observed change submits one pulse with the same snapshot's
amplitude (default .5, 0..1), duration_ms (50, 10..1000) and enabled (true).
Parameter changes alone never vibrate. Disabled, untracked, unbound and gesture
samples consume the token without replay. Same-side pulses replace current
output in Blueprint declaration order (last eligible change wins); no queues or
timers. Every accepted Blueprint resend/replacement and disconnect rebuilds the
baseline, including the same ID/revision. New instances start silent.

Check the **actual current peer** before including feedback:

```python
stats = session.stats()
if (stats.connected and stats.blueprint_supported
        and "blueprint_controller_haptic_v1" in stats.peer_capabilities):
    haptic = BlueprintComponent.controller_haptic(
        "align.left", side="left", pulse_binding="align.left.pulse")
```

`peer_capabilities` comes from that connection's real Hello and is empty offline.
The bridge additionally strips haptics and their exclusively bound state keys
for peers without this capability; shared keys and other components remain.
Local `retain_supported` and the spec SHA cannot detect peer support. Hash
mismatches never disable `blueprint_v1`. Keep `blueprint_pause_ghost_v1` and the
existing line fallback independently. See `examples/controller_haptic.py` for
left/right/both feedback with connection-generation guards; run only with an
idle real headset and a wearer, who must confirm the tactile result.

The same per-peer gating applies to every primitive whose spec declares a
`peer_capability`. The bare-hand operation primitives `menu_action`,
`countdown` and `hand_joystick` require `BLUEPRINT_HAND_OPS_CAPABILITY`
(`blueprint_hand_ops_v1`); without it keep the controller path and do not rely
on a bare-hand STOP row. Headsets advertising
`XR_STATE_UI_CAPTURE_CAPABILITY` also report `XrFrame.ui_capture` (which hands
the menu is using); `None` means unknown. See the builder docstrings and
`docs/blueprint/components/` for the event, acknowledgement and clock rules.

`custom_robot.py` starts with robot control locked. Open the left-palm menu and
touch it with the other hand to unlock, then hold the right controller grip to
drive the example retargeter. Replace `DemoRobot` with the vendor SDK calls;
keep Blueprint state low-frequency and event-driven.

`read_xr.py` remains an intentionally read-only diagnostics example. It uses
the same `XrSession` API but does not declare robot UI because it has no robot
application state to present.

Install from PyPI, or from the Operator checkout for development:

```bash
pip install operator-xr
python -m pip install -e ./python
```

## Live Feed Server

`operator_xr.live_feed` contains the OLCP Live Feed server, bounded stream
queues, depth-fusion reference worker, and XR result publisher. Run it from a
checkout with:

```bash
PYTHONPATH=python python3 -m operator_xr.live_feed --print-plan
PYTHONPATH=python python3 -m operator_xr.live_feed --self-test
```

An installed editable package also provides the `operator-live-feed`
command. Live Feed carries RGB/depth and result streams over OLCP; it is
separate from `operator_xr.xr_bridge`, which exposes local pose, controller,
hand, body, and tracker snapshots.

On startup the server prints its LAN address and a QR code encoding it, so the
headset can be pointed at the right host without typing an IP on a virtual
keyboard — scan it from Live Feed settings via the camera icon next to
"Server host". In Ghostty, Kitty, and WezTerm it uses terminal-native graphics:
the source is an exact square and the terminal computes its width from the
actual cell dimensions, so font aspect ratio cannot stretch it. Other terminals
fall back to high-contrast half-cell blocks. The complete QR remains the last
startup output so its quiet zone is not scrolled away. Pass `--no-qr` to
suppress the code entirely.

The QR encoder is dependency-free (`operator_xr.live_feed.qr`), so no imaging
stack is pulled in just to draw a code on a terminal.

### Building your own Live Feed app

The reference server above is one application of the package. For your own, use
the runtime API directly: `LiveFeedReceiver` owns the sockets, the reader
thread, and the bounded drop-oldest queues, and hands you typed samples.

```python
from operator_xr.live_feed import LiveFeedReceiver, ReceiverConfig

with LiveFeedReceiver(ReceiverConfig()) as receiver:
    for session in receiver.sessions():
        for sample in session.samples():
            if sample.kind == "head_pose":
                print(sample.position, sample.tracking_valid)
```

To send results back, use `session.results` (a `ResultPublisher`). It handles
the `manifest -> fragments -> commit` ordering the headset requires, and keeps
`map_version` increasing so updates are not discarded client-side.

```python
session.results.publish_points(
    map_id="my-map",
    chunk_id="my-map_chunk",   # stable id + upsert = flat headset memory
    points=[DensePoint(x, y, z, r=255, g=140, b=0)],
    operation="upsert",
)
```

| Module | Responsibility |
| --- | --- |
| `protocol.py` | OLCP framing, capability negotiation, capture planning |
| `models.py` | Typed samples, camera models, rigid transforms (no I/O) |
| `decoders.py` | Optional RGB decoding via `ffmpeg` |
| `runtime.py` | Receiver, session, bounded queues, recording |
| `results.py` | Result channel, `ResultPublisher`, `DensePoint` |
| `server.py` | The depth-fusion reference server built from the above |

### Examples

Two runnable examples in `python/examples/`:

```bash
# One-way: headset -> operator_xr, visualised live.
# Terminal dashboard by default; --viewer rerun needs `pip install rerun-sdk`.
python python/examples/live_feed_viewer.py
python python/examples/live_feed_viewer.py --viewer rerun

# Bidirectional: headset -> operator_xr -> headset.
# Turns the head-pose trail into a point cloud and streams it back for the
# headset to render. Confirm with:
#   adb logcat -s godot | grep "Live-pull rendered chunk"
python python/examples/live_feed_roundtrip.py
```

Both accept `--host` / `--push-port` / `--result-port`; start Live Feed mode on
the headset afterwards. The viewer sends one `capture_request` control message
so the XR settings panel can show its input data types, but publishes no
algorithm results, so the capture data path stays one-way.

### Testing the examples without a headset

`operator_xr.live_feed.simulator` is a synthetic headset: it speaks live-push
with the same payload shapes as the real device (walking head pose, controllers,
hands, depth, RGB packets). Run an example in one terminal and the simulator in
another:

```bash
# terminal 1
python python/examples/live_feed_viewer.py

# terminal 2
python -m operator_xr.live_feed.simulator --duration 20
```

It is a development aid, not a headset substitute: RGB packets carry dummy bytes
rather than a real HEVC bitstream, and depth is a flat synthetic plane. Anything
depending on real codec or sensor data still needs `cicd/04_live_feed_e2e.sh` on
a device.

The automated equivalents run in the normal suite:

```bash
cd python
python -m pytest -k "Viewer or HeadTrail or Roundtrip"   # example logic
python -m pytest -m loopback                             # socket round trips
```

For development, install the test extra and run the coverage-gated suite:

```bash
python -m pip install -e './python[test]'
cd python
python -m pytest
```

The suite includes pure-Python unit tests plus loopback integration tests for
the compiled PyO3 bridge. Coverage is measured with branch tracking and must
remain at or above 90%. Real APK-to-Python tracking still requires an Android
XR device and is intentionally kept in the repository's device-test layer.

The six native lifecycle cases that imitate the headset wire protocol are
explicitly marked `fake_headset`; the whole file is marked `loopback`. Pytest
also collects one physical-headset case, so a normal host-only report shows it
as skipped instead of silently omitting hardware coverage:

```bash
# Host-only: includes the reason for the skipped real-device case.
python -m pytest -ra

# Run only the host socket tests that imitate a headset.
python -m pytest -m fake_headset --no-cov

# Real Quest/Pico: app must already be installed, or provide --xr-apk.
python -m pytest -m xr_device --no-cov --run-device --require-device \
  --xr-device auto --adb-serial SERIAL

# CI report includes <skipped> when no device run was requested.
python -m pytest -ra --junitxml=../cicd/results/operator_xr-pytest.xml
```

The real test uses `adb reverse`, launches the normal Teleop/OpenXR path, and
requires continuous valid `XrStateFrame` samples in Python. It never substitutes
a fixture for headset tracking. Pass `--xr-apk ../xr/build/quest/Operator.apk`
or the corresponding Pico APK to install the exact build under test.

The headset connects exactly as it does to an existing bridge. The SDK
advertises itself through Operator discovery; the descriptor enables
`XrStateFrame` v1. Existing `robot-service`, standalone `xr-bridge`, and
LeRobot integrations remain unchanged.

`xr_bridge.start()` returns only after the SDK's core network listeners and
discovery resources are ready. Port conflicts and other startup failures raise
`RuntimeError` directly instead of appearing later only in bridge statistics.
Only one headset owns the SDK stream at a time; a new connection replaces the
old one. Headset reconnects and frame-id resets are handled without restarting
the Python session. Clients that do not advertise `xr_state_v1` are rejected,
with the upgrade hint available through `xr_bridge.stats().last_error`.

## Robot, retargeting, and IK

Implement the five-method `Robot` protocol (`connect`, `disconnect`,
`read_state`, `write`, `stop`). `PoseDeltaRetargeter` provides a safe deadman
and reference-capture mapping: releasing the deadman immediately calls the
robot's `stop`. Pass a custom `IKSolver`, `CallableIK`, or the generic
`DampedLeastSquaresIK` to `operator_xr.control_loop.run`.

Raw controller poses and robot EE targets are deliberately different types:
`frame.controllers.right.pose` is measured XR state;
`EndEffectorTarget.ee_pose` is retargeted robot-space state.

## Several robots from one headset

`operator relay` lets one headset operate several robot programs built on
`XrSession`. Neither the APK nor the robot programs change: the headset
connects to the relay as one ordinary host, and the relay connects to every
robot as one ordinary headset.

```bash
operator relay --robot arm_a=192.168.1.21:63901 --robot arm_b=192.168.1.22:63901
```

```python
from operator_xr.relay import Relay, RelayConfig, RobotEndpoint

config = RelayConfig(robots=(RobotEndpoint("arm_a", "192.168.1.21"),
                             RobotEndpoint("arm_b", "192.168.1.22")))
with Relay(config) as relay:
    relay.run()          # relay.set_focus("arm_b") from another thread
```

Only the focused robot receives frames. The left Y button moves focus to the
next robot, and a head-anchored label names the robot under control. With
`--sync` the cycle also includes "all robots", so every robot follows the same
operator. `--view all` shows every robot side by side in one merged Blueprint
instead of only the focused one. Losing
focus sends neutral frames and then suspends the stream, so the robot's own
frame watchdog stops it. A robot that gains focus receives neutral input
until every controller button is released. The focused robot's Blueprint,
`robot_model` assets, UI events, and video pass through the relay. Connect the
headset to the relay only, never directly to the robots. See
`claw/architecture/multi-robot.md`.

### In-process alternative: `operator_xr.fleet`

When one Python program already owns every robot, `operator_xr.fleet.run_fleet`
drives them from one `XrSession` without a relay. Each `FleetMember` pairs a
`Robot` with its own `Retargeter` (and optional `IKSolver`); `CycleFocus`
moves single-robot focus with a controller button:

```python
from operator_xr.fleet import CycleFocus, FleetMember, run_fleet

run_fleet(
    [
        FleetMember("cell_a", robot_a, PoseDeltaRetargeter(hand="right")),
        FleetMember("cell_b", robot_b, PoseDeltaRetargeter(hand="right")),
    ],
    focus=CycleFocus(["cell_a", "cell_b"], hand="left", button="by_button"),
)
```

Unfocused robots never receive commands and are stopped when focus leaves
them. Every robot starts latched, and so does a robot that gains focus: it
moves only after its retargeter returns `None` at least once (deadman
released). A retargeter without a deadman (body-tracking `OperatorRetargeter`)
therefore never moves its robot here; wrap it in a deadman gate first. The
frame watchdog and any error stop every robot.

## Robot-specific retargeting and the retargeting service

Robot-specific retargeting (Unitree G1/H2, Galbot G1, SO-101) is computed by
the separate `retargeting` library. operator_xr owns the wire protocol and calls
it; the library never learns about Operator or opens a socket.

```bash
pip install 'operator-xr[retargeting]'
pip install ./python                     # from the retargeting repository
operator serve --service retargeting --host 0.0.0.0 --port 8000
```

`GET /healthz` and `GET /v1/profiles` report the profiles this host can serve
and why any are unavailable; `WS /v1/retarget` runs one warm-started, latest-only
solver session for an Inside Robot in the headset. `operator-retargeting` is
an alias of the same command.

The same profiles drive a host-side control loop, so an Outside Robot solves
exactly what the headset would have:

```python
from operator_xr.integrations.retargeting import OperatorRetargeter

retargeter = OperatorRetargeter("unitree_g1", source="body")
# or source="controller" for end-effector profiles such as SO-101
operator_xr.control_loop.run(robot, retargeter)
# Its automatically owned session requests the retargeter's required streams.
```

## Debugging

`xr_bridge.stats()` exposes connection state, frame/parse counts, last frame and
last error. `FrameRecorder` and `ReplaySession` in `operator_xr.replay` record
and deterministically replay the same immutable `XrFrame` model.

## Existing hosted workflow

Stable Python backends can still run behind the standalone bridge with
`operator_xr.hosted.serve`. It implements the existing length-prefixed adapter
protocol; point `xr-bridge --adapter-endpoint tcp:127.0.0.1:63910` at it. This
mode is intentionally separate from the embedded `xr_bridge.start()` mode.
Pass a `operator_xr.hosted.HostedBlueprint` to `serve`, `serve_async`, or
`create_server` to publish the same Blueprint/state/event contract through the
standalone bridge. The BrainCo Revo2 service is the reference hosted example.
Its runnable entry point is `revo2_thor_service.py` in the `brainco-revo2`
project (outside this repository).
