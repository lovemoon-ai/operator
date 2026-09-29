# Multi-robot Operation (1:N)

Can one operator, in one headset, control several remote robots at once?
Yes. There are two topologies, and only one of them works today:

| Topology | Headset sessions | Status |
| --- | --- | --- |
| **A. Host fan-out** | One host session. The host drives N robots behind it. | Supported. `operator_xr.fleet` implements the control loop. The APK is unchanged. |
| **B. Headset multi-session** | N host sessions, one per robot host. | Not supported. The design is below; it needs XR client work and one additive protocol message. |

Both topologies share one operating model: **control focus**. At every
instant the operator can see which robots a gesture can move, and a robot only
starts moving after its deadman has been released and re-engaged.

## Operating modes

"Controlling several robots" means one of four modes. They differ in what the
operator's hands do:

| Mode | What moves | Typical use | Needs |
| --- | --- | --- | --- |
| Hand split | Left hand drives robot A and right hand drives robot B, both live. | Two single arms, or an arm plus a mobile base. | One retargeter per hand. Each has its own deadman. |
| Focus switch | One robot (or one group) at a time. A button or menu moves the focus. | Several stations or cells, tended one at a time. | A focus selector. The newly focused robot starts latched. |
| Supervisory | One robot is under control. The others are only monitored (state, video, Blueprint). | Fleet oversight, with intervention on demand. | Monitoring data for robots outside the focus. |
| Broadcast | One gesture drives several robots. | Synchronised demonstrations, identical cells. | Explicit opt-in. It is never the default. |

The existing dual SO-101 rig is already the hand-split mode with one host and
two arms: independent `left_*` / `right_*` controls, independent deadmen, and
per-side control-frame telemetry. See `rust-agent.md` and `wire-protocol.md`.

## What assumes "one" today

A host session is 1:1 (`overview.md`, Layers). The limits sit in the
following places.

Headset (`xr/`):

- `scripts/app/modes/teleop_controller.gd` holds one scalar each of
  `HostSession`, `DeviceDescriptor`, `BlueprintRuntime`, `CommandSender`,
  `XrStateSender`, host capture, and the active `TeleopTarget`. The
  single-stream invariant means only one of DeviceCommand, XrStateFrame, or
  XRT Tracking is active at a time.
- The scene has one ctrl `TcpHandler`, one `TrackingProvider` / `ControlMode`
  (one deadman latch set), and one `RobotView` (`LiveVideoView`).
- `addons/live_video/live_video_view.gd` obtains the Android decoder through
  `Engine.get_singleton`, a single MediaCodec plugin for the whole process.
- `scripts/network/clock_sync.gd` keeps its offset and RTT in `static var`s.
  Several `RobotClockSync` instances would overwrite each other.
- Blueprint external views (`video_panel`, `controller_help`,
  `control_frame`, `dense_map`) map onto single views owned by the
  controller. Robot scopes share the same world, head, controller, and palm
  anchors.
- Host capture runs one `CapturePipeline` (one camera and encoder), which
  pushes `media_up` to one session peer.
- `scripts/ui/teleop_settings_panel.gd` persists one `ip` / `port` /
  `protocol`, and auto-connect uses it.
- The tracking interlock in `scripts/input/xr_state_sender.gd` drops its one
  ctrl connection. The client has no e-stop message. Safety relies on the
  deadman bit, stopping the stream, closing the connection, and robot-side
  watchdogs.

Already reusable per connection: `HostSession`, `Session`, `TcpHandler`,
`UdpVideoHandler` (binds an ephemeral port), `OutsideRobotTarget`,
`BlueprintRuntime`, `RobotModelView`, and the content-addressed robot asset
cache. Discovery already lists many hosts (`_known_robots`, keyed by
protocol, IP, and port). Host permissions are already keyed by host address and
declaration hash. The headset only dials out to hosts (ctrl, telemetry, video),
so N sessions do not collide on local ports. The one fixed local bind is the
UDP discovery listener, and it is shared.

Host (`rust/`, `python/`):

- Per bridge instance, an SDK-mode bridge serves exactly one headset: a newer
  connection replaces the old one (`xr-bridge/src/pose_server.rs`). Media,
  streams, and Blueprint ownership follow the newest headset (`sdk.rs`,
  `media.rs`).
- `robot-adapter` serves one bridge connection and one `Device`
  (`robot-adapter/src/server.rs`). `robot-service` is one config, one device,
  and one bridge. A bridge dials exactly one `adapter_endpoint`.
- `DeviceDescriptor` has one `device` and one `control_schema`. The protocol
  has no host, robot, or operator identity: no id in the beacon, `Hello`,
  descriptor, or `DeviceCommand`. The headset tells hosts apart only by
  IP:port and a display name, and neither is guaranteed unique.
- None of this is process-global. xr-bridge has no statics. Each Python
  `XrSession` owns its own native runtime thread and ports. The only Python
  singleton is the `xr_bridge.start()` convenience wrapper. One process can
  therefore run several bridges if each has distinct ports and a distinct
  `name` (mDNS instance).

Adapter mode currently lets **several headsets** connect to one
`robot-service`, and their `DeviceCommand`s overwrite each other in the same
latest-wins `watch` channel. That is the inverse (N:1) problem: two operators
can fight over one robot. It is outside this document's scope, but any
multi-robot deployment must avoid running it that way.

## A. Host fan-out (supported)

```text
headset --(one host session: xr_state, Blueprint, video)--> Python host
                                                            |-- run_fleet
                                                            |    |-- FleetMember a: Retargeter -> [IK] -> Robot a
                                                            |    |-- FleetMember b: Retargeter -> [IK] -> Robot b
                                                            |    `-- ...
                                                            `-- one Blueprint showing every robot
```

The headset sees one ordinary host. The host owns how its robots are reached,
for example a vendor SDK, DDS, or ROS on the robot's own network. Hosts
already own robot policy, so nothing in the headset contract changes.

`operator_xr.fleet.run_fleet(members, session=..., focus=..., initial_focus=...)`
is the managed loop. It is the 1:N sibling of `control_loop.run`.

- **Members.** A `FleetMember` is a name, a `Robot`, a `Retargeter`, and an
  optional `IKSolver`. Names must be unique.
- **Streams.** An owned `XrSession` requests the union of every
  retargeter's `required_streams`. A supplied session must already cover that
  union.
- **Focus.** `focus` is a callable, `XrFrame -> names | None`, where `None`
  keeps the current focus. Without a selector, the focus is fixed at
  `initial_focus` (default: every member). A fixed focus is the hand-split
  mode, with each retargeter bound to a different hand. `CycleFocus(names,
  hand=..., button=...)` is the built-in focus-switch selector: a press edge
  moves single-robot focus to the next name. A Blueprint `input_binding` or
  menu event can drive a custom selector the same way.
- **Safety rules** (in addition to each robot's own limits):
  - A robot outside the focus never receives a command. Losing focus calls
    `stop()` and resets its retargeter.
  - Every robot starts latched. So does a robot that gains focus or survives
    a watchdog stop. A latched robot ignores commands until its retargeter
    returns `None` (deadman released) at least once. Moving the focus while
    the grip is held therefore never starts the new robot. The retargeter is
    reset on every latched frame, so its reference is captured fresh at
    re-engagement. Any `None` clears the latch, so `None` must mean
    "no command" (deadman released, or tracking/state unavailable) and the
    retargeter must re-anchor after `reset()` instead of jumping to an
    absolute target. A retargeter with no deadman, such as body-tracking
    `OperatorRetargeter(source="body")`, never returns `None` while
    tracking and so never moves its robot under `run_fleet`; such members
    need a deadman-gated wrapper.
  - The XR-frame watchdog stops every robot, not only the focused ones.
  - Fail-stop-all: any exception, including an unknown focus name, stops and
    disconnects every robot before propagating.
  - Broadcast happens only when the caller binds several focused members to
    the same hand.

The limits of topology A all come from the single host session. The host
publishes one Blueprint, so it places each robot's `robot_model`, labels, and
status lamps itself, and it shows the focus through bound state. The headset
decodes one video feed, so the host must composite streams or switch them to
the focused robot's camera. Robots on other networks add a hop between host and
robot. Robots that are only reachable through their own `robot-service` need a
`Robot` implementation that speaks the adapter protocol. That implementation
does not exist yet (see Follow-ups).

## B. Headset multi-session (design, not implemented)

Here the headset holds N ordinary 1:1 host sessions at the same time. Each
host still sees exactly one headset, so hosts and bridges need no change beyond
the optional focus message below. The design keeps the principles in
`overview.md`. Principle 5 matters most: the **headset owns control
arbitration**. No host can take focus, and a host can at most request it.

### Session set

- A `HostSessionSet` owns N `HostSession`s, each with its own ctrl
  `TcpHandler`, telemetry, video handler, and `RobotClockSync`. The static
  offset in `clock_sync.gd` becomes per-instance state, keyed by session.
- The session key is an optional `host_id` when the host advertises one
  (additive: a stable id in the beacon and the descriptor `device` block),
  otherwise IP:port. Permissions, overrides, and the saved endpoint list use
  the same key.
- The teleop settings persist an endpoint list plus the default focus.
  Auto-connect restores the list. N is capped by a local limit (initially 4),
  because every session costs sockets, Blueprint assets, and render budget.

### Control focus

- One headset-local `ControlFocus` maps each hand (or both) to at most one
  session. Only focused sessions receive a command stream: `DeviceCommand` or
  `XrStateFrame`, whichever their descriptor selects. The single-stream
  invariant still holds per session.
- Unfocused sessions receive **no motion stream**. Today that already means
  "robot holds" through the robot-side watchdog, so it is safe with existing
  hosts.
- The deadman latches on every focus change, as in topology A. The newly
  focused session gets motion only after a release and re-engage. `ControlMode`
  latches are cleared on each focus change.
- Operator affordances (headset-owned, never Blueprint-driven) are a focus
  ring or tint on the focused scope, a system-menu entry per session, and an
  optional controller shortcut to cycle focus.
- Global interlocks apply to every session. The tracking interlock, the
  settings-open input guard, pause/unfocus, and Teleop exit stop or close all
  sessions, not only the focused one.

### Optional protocol addition: `control_focus_v1`

Supervisory mode needs tracking or media to keep flowing to an unfocused host
without that host moving its robot. Streaming without a focus signal would be
unsafe, because the embedded path has no robot-independent neutral command.
The design therefore adds one ctrl message, used only with hosts that
advertise it:

```json
{"schema": "operator.control_focus.v1", "focused": false, "hands": []}
```

- The headset advertises `control_focus_v1` in `Hello.capabilities`, and a
  host opts in with `capabilities.control_focus_v1: true` in its descriptor.
- The headset sends the message after negotiation and on every focus change.
  An opted-in host must treat `focused: false` as "stop and hold", exactly
  like a released deadman.
- Hosts that do not opt in keep today's behaviour and receive no stream while
  unfocused. The bridge exposes the message to Python as session state.
  `run_fleet`-style gating is the host-side reference behaviour.

### Views and media

- Each session gets its own `BlueprintRuntime` under its own scope root. The
  headset lays the scopes out, for example side by side or as per-session
  workspace offsets stored locally like the recenter offset. Hosts never
  position themselves relative to each other. Singleton external views
  (`video_panel`, `controller_help`, `control_frame`, `dense_map`) bind to
  the focused session.
- Video starts as **focused session only**. The decoder is a process-wide
  plugin singleton, so a focus change reconfigures the one `LiveVideoView` to
  the new session's feed. The bridge's SPS/PPS priming makes the switch cost
  one keyframe. Decoding several feeds at once needs decoder-plugin work
  (multiple MediaCodec instances) and a budget check on Quest and PICO.
- Host capture (`capture_streams`) is granted to at most one session at a
  time, because there is one camera and encoder pipeline. The permission table
  is already per host.

## Choosing a topology

| Need | Use |
| --- | --- |
| Robots reachable from one machine, one operator program | A |
| Robots already running their own `robot-service` / SDK host, unchanged | B |
| Hand split or focus switch among robots that share one host program | A |
| Robots owned by different teams or programs that must not share a process | B |
| Several simultaneous videos | A with host-side compositing. In B this waits for multi-decoder work. |

Topology A is the recommended path now. Topology B is the long-term general
form, and it is additive: every session remains a normal 1:1 host session.

## Follow-ups

These are proposed work items. They are not created as issues here.

1. XR: make `RobotClockSync` state per-instance (prerequisite for B, small).
2. Protocol: optional `host_id` in the discovery beacon and descriptor `device`
   block. XR keys sessions, permissions, and settings by it.
3. XR: `HostSessionSet` plus `ControlFocus`, with focus-switch mode only:
   focused-only streaming, focus latch, all-session interlocks, and an endpoint
   list in settings. Include device tests for focus change with the grip held.
4. XR: per-session Blueprint scopes with a headset-owned layout, and
   singleton external views bound to focus.
5. Protocol + bridge + Python: `control_focus_v1` for supervisory mode.
6. XR plugin: multiple simultaneous video decoders, with performance budgets.
7. Python: a `Robot` that drives a remote `robot-service` over the adapter
   boundary, so `run_fleet` can include existing Rust-adapter robots.
8. Rust: reject or arbitrate a second headset on adapter-mode `robot-service`,
   instead of merging commands latest-wins (the N:1 hazard above).
