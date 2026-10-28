# Multi-robot Operation (1:N)

One operator, in one headset, can operate several remote robots through the
**1:N relay** (`operator_xr.relay`, `operator relay`). The relay is a new
host-side component, and it changes nothing else:

- **The APK is unchanged.** The headset sees one ordinary `XrSession` host.
- **Robot programs are unchanged.** Every robot program built on `XrSession`
  sees one ordinary headset.
- **Headset-owned control focus** decides which robots receive motion: one
  robot at a time, or, in sync mode, all robots following the same operator.
  The relay implements it with the same rules the headset uses today:
  suspended streams, neutral input, and deadman latching.

```text
                         one host session                       N ordinary headset sessions
headset (unchanged APK) ------------------> operator relay ----> robot program A (XrSession, unchanged)
   xr_state, Blueprint,                     |  focus + latch  --> robot program B (XrSession, unchanged)
   events, video                            |  asset proxy    --> ...
                                            `  video switch
```

The relay targets robot programs built on `XrSession` (the embedded
`operator_xr` path). The older `robot-service` / `DeviceCommand` stack is out
of scope. Its adapter mode also lets several headsets overwrite each other's
commands, so never run it next to a relay.

## Channels

| Channel | Toward the headset | Toward each robot |
| --- | --- | --- |
| Handshake | An `XrSession` descriptor. `xr_stream` requests the union of every robot's streams. The descriptor advertises one video feed and `blueprint_v1`. | `Hello` carrying the connected headset's real capabilities, limited to what the relay carries (see [Capabilities](#capabilities)). It never advertises `capture_streams_v1`. |
| `XrStateFrame` | Received once. | Only the focused robot receives frames, reduced to the streams it requested. Each link has its own increasing `frame_id`. Timestamps pass through unchanged. |
| Blueprint / state | The focused robot's Blueprint, passed through with its own id, revision, and state sequence. The relay makes the changes listed below. | Received from every robot and cached. |
| `BlueprintEvent` | Received. | Sent only to the robot whose Blueprint id and revision match the active Blueprint. Events on the relay's focus label are dropped. |
| `robot_model` assets | Served by the relay's asset proxy. `asset_port` is rewritten to the proxy. | Fetched on demand from the robot that declared the hash. The proxy verifies size and SHA-256 before serving. |
| Video | One feed that follows focus. | The relay taps every robot's feed continuously. |
| Capture streams, legacy telemetry | Not relayed. | The robot sees the documented "capture unsupported" status and degrades. |

The relay changes the focused robot's Blueprint in three ways:

- It rewrites `asset_port` on `robot_model` components.
- It drops `video_panel` when that robot's video cannot be relayed.
- It appends a head-anchored label, for example `Controlling: arm_b (2/3) · Y: next robot`.

A robot without a Blueprint, or while disconnected, gets a relay-owned
Blueprint (`operator_relay`) that contains only the label.

Data only flows to the host that declared it (overview principle 3). A robot
that did not request `body` never receives the operator's body pose just
because another robot behind the relay did.

## Capabilities

A robot must see the operator's headset, not the relay. The relay reads the
headset's actual `Hello` (`XrSession.stats().peer_capabilities`) and sends
every robot a `Hello` built by `robot_hello_capabilities`:

- always `xr_state_v1` and `dedicated_telemetry_v1`, which describe the
  relay-to-robot link itself;
- the headset's own tokens the relay carries end to end: `blueprint_v1`, its
  `blueprint_v1@sha256:` digests, `blueprint_pause_ghost_v1`,
  `blueprint_controller_haptic_v1`, `hand_tracking`, `body_tracking`,
  `motion_trackers`, and `controller`;
- never `capture_streams_v1` (headset media is not relayed), and never a token
  the relay does not know, so a robot is not promised a feature that cannot
  reach the operator.

Before any headset connects, and as soon as it disconnects, robots see the
baseline: the link tokens plus the relay's own `blueprint_v1` and digest, and
no optional feature. A robot therefore never inherits an earlier headset's
capabilities, and capability-gated code (`controller_haptic`, pause ghost
`auto` mode) picks its conservative fallback. `Hello` is exchanged once per
connection, so a change re-dials every robot. Each robot sees an ordinary
headset replacement: it republishes its Blueprint, and the relay re-latches it.
The robot's own bridge then gates `controller_haptic` and its exclusive state
keys per connection exactly as it would for that headset directly, and the
relay's upstream bridge applies the same gate toward the headset.

## Focus sets and views

The focus is a set of robots. The focus button cycles through the targets
`robot 1 → robot 2 → … → robot N`. With `sync` enabled, the cycle also
contains `all robots`, and `initial_focus="*"` starts there. Every robot in
the set receives the same frame, filtered to that robot's own streams. Latches
are per robot: a robot that joins the set is latched, while robots that stay
in the set across a change keep moving. The primary robot is the first in
the set. It provides the video and the hand- or head-anchored UI.

The view (`view`) decides what the headset shows:

| View | Headset Blueprint |
| --- | --- |
| `focused` (default) | The primary robot's own Blueprint, passed through with its ids, as described above. |
| `all` | One relay-owned Blueprint (`operator_relay`) that merges every connected robot. |

In the `all` view:

- Component ids and bound state keys are prefixed (`alpha:arm`,
  `alpha:arm.joints`), as are component references (`placement_target`,
  `item_key`), so two copies of the same program never collide.
- World-anchored scenes are spread along X, `spacing` metres apart and
  centred on the operator.
- Hand- and head-anchored components, and singleton primitives (lighting,
  video panel, controller help, `input_binding`, ...), come only from the
  primary robot.
- Operator-space primitives, `controller_haptic` and the pause ghosts
  `controller_model` / `hand_model`, also come only from the primary robot and
  are never spread: the operator's hands belong to one robot at a time, and a
  ghost must stay where the hand really was.
- `menu_item` and `menu_select` rows from every robot share the system menu,
  titled with the robot name. `target_component` and `secondary_item_key` are
  prefixed like other references, and an `input_binding` without a target is
  pinned to the primary's only `robot_model`, so recentering still works with
  several models in the scene.
- Each robot's `BlueprintState` becomes a namespaced patch on the merged state.
- Events are routed back by prefix and rewritten into that robot's own
  Blueprint id, revision, and component id.

The relay republishes the merged Blueprint when a robot's structure,
connection, or the focus changes. The last happens because the focus label and
the primary-owned components change.

## Control focus and safety

Principle 5 of the overview says the headset owns control arbitration. The
relay is the headset's arbiter for everything behind it. No robot program
can take focus.

- **Only focused robots receive frames.** For every other robot the
  stream is suspended with the connection kept open. This is exactly what
  the APK does when it suspends teleop, so the robot's own frame watchdog
  (`control_loop.run`: 0.5 s) stops it.
- **Losing focus sends neutral frames first.** A neutral frame zeroes every
  controller input value (as the APK's settings-page input guard does) and
  withholds hands, body, and motion trackers. The SDK treats a missing input
  object or key as unknown and keeps a held input held, so a neutral frame
  always carries an explicit input object that zeroes every key seen on that
  side, and an untracked controller for a side that has gone missing. The robot's bridge is
  latest-wins, so the last frame a robot outside the focus can read, even
  through `XrSession.latest()`, is neutral rather than a held grip.
- **The latch.** Every robot starts latched. A robot re-latches when it
  joins the focus set, after reconnecting, and after an upstream frame gap
  (`gap_timeout`, 0.25 s, which also releases every focused robot with
  neutral frames). While
  latched it receives neutral frames, until no controller button (grip,
  trigger, face buttons) is held. Only then does the real stream resume.
  Moving focus while squeezing the grip therefore never starts the next
  robot.
- **The focus button.** Its press edge cycles focus. The default is left Y,
  `left:by_button`. It can be configured, or disabled in favour of
  `Relay.set_focus()`. The button is zeroed in every forwarded frame, so no
  robot ever sees it.
- **Relay shutdown** releases the focused robot with neutral frames before it
  closes anything.

The latch keys on controller buttons. Optical-hand and body data are withheld
while latched, but the relay cannot detect an optical-hand "fist" deadman
that is still held at the moment the controllers are released. Robot
programs with bare-hand or body-only control rely on their own engage logic
at that instant, just as they do on a fresh headset connection.

Forwarded frames keep the headset's input-object membership (the SDK
snapshot's `input_present`): a controller that sent no input object reaches
the robot without one, so "input unknown" stays unknown instead of becoming
"released". The forwarding loop follows the SDK receive cursor, which also
survives headset reconnects that reset `frame_id`.

The relay's single upstream session is latest-wins, like any `XrSession`.
Input states shorter than a frame interval can be coalesced away, so a
release is only observed if it lasts at least one relayed frame. Human
releases last far longer than that.

## Video

Every robot's timed-video feed is tapped continuously (`VideoTap`), and each
robot's latest VPS/SPS/PPS is cached. The upstream feed is a command source
(`python -m operator_xr.relay.video_pipe`) fed with the focused robot's NALs
(`FocusedVideo`). After a focus change, the new robot's cached parameter sets
are emitted immediately before its next keyframe, and everything up to that
keyframe is dropped. The headset decoder therefore never receives a P-frame
that references another robot's picture. The cost of a switch is waiting for
that robot's next keyframe.

The relay descriptor copies the first robot's feed (codec, size, fps,
stereo). A robot whose feed differs in codec, size, or stereo layout is
not relayed, and its Blueprint's `video_panel` is removed, so the headset
never shows another robot's picture under this robot's UI. `RobotEndpoint.video_feed`
selects a feed by name. Otherwise the robot's first feed is used.

## Deployment

```bash
operator relay \
  --robot arm_a=192.168.1.21:63901 \
  --robot arm_b=192.168.1.22:63901#wrist \
  --focus-button left:by_button
# every arm follows the operator, all shown side by side:
operator relay --robot a=... --robot b=... --sync --initial-focus '*' --view all
```

A runnable demo, with two or more MuJoCo SO-101 arms following one operator,
lives in the `so101-1toN` project outside this repository. Its
`main.py --check` runs the whole stack headless.

- The headset connects to the relay (it is discovered as `operator-relay`).
  Headsets must not also connect directly to the robots. An `XrSession`
  bridge keeps only its newest headset, so a direct connection and the relay
  would keep replacing each other.
- The robot programs still broadcast discovery beacons, so their entries
  appear in the headset's host list. Connect to the relay entry only.
- All robots must answer the relay's `Hello` at startup (`connect_timeout`),
  because the union of their streams fixes the upstream descriptor. After
  startup, robots may restart: the relay reconnects, re-latches, and reloads
  their Blueprint. A new stream request after a restart is not picked up
  until the relay restarts.
- Latency: one extra hop, both TCP. It costs a few milliseconds on a LAN.

## Code map

| Path | Role |
| --- | --- |
| `python/operator_xr/relay/policy.py` | Pure policy: `FocusController`, neutral frames, stream restriction, Blueprint rewrite. |
| `python/operator_xr/relay/links.py` | `RobotLink` (headset-shaped ctrl client with reconnect), `VideoTap`, `FocusedVideo`. |
| `python/operator_xr/relay/servers.py` | `AssetProxy`, `AnnexBPipe`. |
| `python/operator_xr/relay/runtime.py` | `Relay` / `RelayConfig`: wiring, forwarding loop, headset capability following, Blueprint and event routing. |
| `python/operator_xr/relay/wire.py` | Robot `Hello` capabilities, command envelope, timed-video codec, NAL classification. |
| `python/tests/test_relay_policy.py` | Unit tests for every rule above. |
| `python/tests/test_relay_loopback.py` | End to end: fake headset → relay → two real `XrSession` robot programs (focus, latch, streams, Blueprint, events, video). |
| `python/tests/test_real_headset.py::test_relay_routes_real_headset_to_the_focused_robot` | Device test: the installed, unmodified APK → relay → two `XrSession` robots; only the focused robot receives real tracking, and focus moves it (`pytest -m xr_device --run-device`). |

## In-process alternative: `operator_xr.fleet`

When one Python program owns every robot directly (its own `Robot`
implementations, no separate robot programs), `operator_xr.fleet.run_fleet`
fans one `XrSession` out to N `(Robot, Retargeter, IKSolver)` members in
process. It uses the same focus rules: unfocused members get no commands and
are stopped, and members start latched and re-latch on focus gain and after a
watchdog stop. Its latch clears only when a member's retargeter returns
`None`, so a deadman-less retargeter (body-tracking `OperatorRetargeter`)
never moves its robot there. Use the relay when the robots are separate
`XrSession` programs that must stay unchanged; use `fleet` when writing one
program for all of them.

## What still assumes one host

The relay is needed because the headset is built around a single host
session. These are the limits a future headset-side design would lift:

- `xr/scripts/app/modes/teleop_controller.gd` holds one `HostSession`,
  `BlueprintRuntime`, `CommandSender`, `XrStateSender`, and host capture.
  The scene has one ctrl `TcpHandler`, one `ControlMode` (deadman latches),
  and one `LiveVideoView`.
- The Android video decoder is a process-wide plugin singleton
  (`live_video_view.gd`, `Engine.get_singleton`).
- `scripts/network/clock_sync.gd` keeps its offset in `static var`s.
- Blueprint external views (`video_panel`, `controller_help`,
  `control_frame`, `dense_map`) bind to single controller-owned views.
- Teleop settings persist one endpoint. The protocol has no host id: the
  beacon, `Hello`, and descriptor identify hosts only by IP:port and a
  display name.

Already reusable per connection: `HostSession`, `Session`, `TcpHandler`,
`UdpVideoHandler`, `BlueprintRuntime`, `RobotModelView`, the
content-addressed asset cache, and discovery (which already lists many
hosts).

## Future: headset multi-session

If robots must also be operated directly, without a relay host, the headset
could hold N ordinary 1:1 host sessions under the same focus rules:

- a `HostSessionSet` with a per-instance `RobotClockSync`;
- an endpoint list in settings;
- focused-only streaming, and a latch on every focus change;
- global interlocks (tracking loss, settings open, pause, exit) that apply to
  all sessions;
- one Blueprint scope per session, laid out by the headset;
- video from the focused session only, until multiple decoders exist.

Supervisory monitoring, where tracking keeps flowing to hosts outside the
focus, would need an opt-in `control_focus_v1` ctrl message that such hosts
must treat as "hold". Hosts would not change otherwise. The relay's
`FocusController` is the reference behaviour for that design.

## Follow-ups

These are proposed work items. No issues have been created for them.

1. Relay `all` view: let the operator place robot scenes (today the layout is
   a fixed spacing along X), and add per-robot video in the merged view once
   the headset can decode several streams.
2. Relay: forward `capture_streams` (headset camera) to the focused robot,
   with the grant made to the relay host.
3. Relay: pick up a changed `xr_stream` request after a robot restarts
   (currently fixed at relay start).
4. XR: per-instance `RobotClockSync`, an optional `host_id` in the beacon and
   descriptor, then headset multi-session as described above.
5. XR plugin: multiple simultaneous video decoders.
6. Rust: reject or arbitrate a second headset on adapter-mode `robot-service`.
7. Relay: offer the upstream feed over `udp` / `auto` transport (it is TCP
   only today; robot feeds are always tapped over their TCP port).
