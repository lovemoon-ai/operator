# Blueprint Architecture

Blueprint is Operator's mode-independent declarative XR UI contract. A host
publishes a versioned component tree, latest-wins state snapshots, and receives
ordered interaction events. The headset owns rendering and interaction; a
host cannot send executable code, Godot scenes, shaders, or arbitrary resource
paths. The `robot_model` primitive accepts a restricted data-only model asset.

The current production adapter connects Blueprint to Outside Robot Teleop. The
contract and XR runtime do not depend on Teleop, so VR operation, Realtime Feed,
or another mode can attach the same runtime to its own lifecycle and transport.
Inside Robot remains independent because it has no external robot session.

## Canonical Primitive Spec

`specs/blueprint/v1.json` is the only hand-maintained source of truth for:

- wire schema names, command names, capability name, and limits;
- supported anchors and transform fields;
- every primitive's host kind, implementation key, singleton rule, and allowed
  anchors;
- property names, types, defaults, string enumerations, numeric ranges, and array length bounds;
- state bindings, required bindings, binding groups, and emitted events;
- whether a primitive supports headset-side visibility overrides.

Run this after changing the spec:

```bash
python3 scripts/generate_blueprint_spec.py
```

The generator writes checked-in bindings for all three consumers:

- `python/operator_xr/_blueprint_spec.py`
- `rust/crates/teleop-protocol/src/blueprint_spec.rs`
- `xr/scripts/contracts/blueprint/blueprint_spec.gd`

**Every Blueprint change must update the component reference site in the same
change** (see "Blueprint component docs" in `AGENTS.md`).
The component reference site under `docs/blueprint/` (`index.html`, per-component
Markdown, `llms.txt`, `llms-full.txt`, `spec.json`) is generated from the same
spec plus the `BlueprintComponent` builder signatures and docstrings in
`python/operator_xr/blueprint.py`; every primitive needs a documented builder,
a runnable example in `scripts/blueprint_docs/examples/<type>.py` (validated by
the test against the SDK), and a cartoon SVG in
`scripts/blueprint_docs/illustrations.py` (written to `docs/blueprint/illustrations/`).
The site shows Python, Rust and C++ tabs. Rust and C++ have no per-type
builders: their examples are the Python example's wire JSON passed to
`BlueprintPublisher::set_blueprint_json`, generated into
`rust/crates/operator/tests/blueprint_docs_examples.rs` and
`cpp/liboperator/tests/blueprint_docs_examples_test.cpp`, which `cargo test`
and the liboperator CMake tests compile and run.
Regenerate it with `python3 scripts/generate_blueprint_docs.py`; its `--check`
mode also runs in `cicd/validate_xr_features.py` and `python/tests/test_blueprint_docs.py`.

`python3 scripts/generate_blueprint_spec.py --check` fails when a generated
binding is stale. `cicd/validate_xr_features.py` runs that check as part of the
normal static validation path. The generator rejects unknown field keywords,
constraint kinds, event shapes, anchor tracking kinds, and host kinds. Adding a
new semantic therefore requires updating the generator and every consumer
instead of silently producing bindings that no runtime understands.

Generated conformance cases define the accepted value types. Python, Rust, and
GDScript tests all execute those same cases. Array lengths and numeric ranges
are part of each binding contract (`length` is exact, `max_length` an upper
bound), and a state key reused by multiple
components must have the same value contract; whether a binding is required on
the component, or carries implementation semantics such as freshness, does not
change the value type of that shared key. String colors use HTML hexadecimal
forms (`#rgb`, `#rgba`, `#rrggbb`, or `#rrggbbaa`); arbitrary color names are
not part of the wire contract.

Envelope counters and timestamps use non-negative JSON integers, not integral
JSON floats, and are capped at signed 64-bit maximum so Python, Rust, and Godot
accept exactly the same wire values. The canonical conformance cases cover this
separately from primitive fields whose `integer` type intentionally accepts an
integral numeric value such as `1.0`.

For `fingertip_tactile`, the optional `sample` binding is a freshness token.
When present, the headset refreshes tactile age only when that integer changes;
unrelated Blueprint state updates therefore cannot make an old sensor sample
look fresh.

The XR tests also compare the generated spec against explicit implementation
registries for anchors, node primitives, interaction events, and mode-owned
external views, including every property, binding, and event consumed by each
implementation. A new primitive field or anchor cannot be added to the spec
without a corresponding headset implementation and test update.

## System and Robot Scopes

Outside/Operator has two independent `BlueprintRuntime` instances. The local
system Blueprint owns connection controls and controller status lamps; it lives
for the Teleop scene and survives disconnect. The robot Blueprint owns models,
application input bindings and their state; disconnect destroys that scope and
cancels pending input/acknowledgements. Runtime ownership, not an ID/action-name
prefix, determines authority. Only events from the locally created system runtime
reach the allowlisted `connection.toggle` and `view.recenter` handlers. Robot
events continue through the session to their host, even if they use those names.

The system menu reconnects the selected/saved endpoint and disconnects through
the existing connection manager. It cannot receive a new endpoint from remote
Blueprint properties. Local connection truth overrides any stale robot-ready
state. Controller lamps are grey when disconnected, flashing blue while
connecting or resetting, orange when reset is required, and green when ready.
Robot messages and errors appear in the controller menu, not a head-locked HUD.

## Unified System Menu and Input Bindings

`menu_item` contributes a row to the **system-owned** menu, not a scene node.
`palm_menu` and `controller_menu` remain compatible declaration forms with host
kind `system_menu`; neither allocates a panel or listens for input. Legacy
anchors/transforms no longer position menus: placement is exclusively local.
`controller_menu` can contribute its existing secondary action as a second row.
Remote visibility overrides apply only to remote items, never the system menu.
`menu_select` is a robot row showing a bound string `value`; clicking it opens
a world-space dialog in front of the user (`menu_select_dialog.gd`, an in-panel
paged option list because OptionButton popups never reach composition-layer
viewports) with Confirm/Cancel. Confirm emits the chosen option string through
the row's source token; disconnect, replacement, removal, hiding or
`available=false` closes the dialog without an event.

`SystemMenuHost` creates one `system_menu_view.gd` for the active Teleop scene.
Its local Blueprint declares connection and recenter items plus status lamps.
`MenuComposer` combines these fixed system rows with paginated robot rows.
Both hand and controller input present the same content on that one panel:
left-palm pose plus opposite index touch, or left Menu plus right-controller ray.
Only one presenter is active, selected by the shared source arbitration (including
Pico stale-profile recovery). Switching source closes/cancels the old interaction;
held Menu or an already-touching finger cannot activate the new presenter.

An optional `item_key` explicitly merges identical declarations **within one
Blueprint**; empty keys keep rows distinct. No merging by text/action-name occurs.
Python, Rust and XR reject shared-key conflicts in actions, labels, state bindings,
defaults, and override policy. The first declaration is canonical and retains its
original event identity; hiding either alias hides the merged row. Controller
secondary rows have their own optional `secondary_item_key`. Local and remote
items never share an identity namespace.

Every composed row carries an internal source-runtime/generation/Blueprint/
component/event token. Clicks are checked against the live item and expected
bound value before the originating runtime emits its original `BlueprintEvent`.
Only the locally created runtime reaches local connection/recenter callbacks;
remote actions named `connection.toggle` or `view.recenter` still go to the robot.
Disconnect/replacement/suspension invalidate old tokens. Changing pages, item
state, source or visibility cancels active presses, and disconnect removes only
remote contributions. Normal Button cancellation sends an outside mouse motion
before release, clearing Godot's `pressing_inside` state instead of firing a click.

`text_input` is the free-text counterpart of `menu_item` (same host kind,
anchor, `item_key` and visibility rules). Its row shows the host-echoed string
`value` binding, or `placeholder` while that is empty. Selecting it switches the
same panel into an editor state: a `LineEdit` capped at `max_length`, the shared
`VirtualKeyboardBar` (prose layout: space bar and sentence punctuation), and
Cancel / `submit_text` buttons; the panel widens so keys stay finger-sized.
Keys, the field and both buttons are ordinary action rects, so the ray and
index-touch presenters hit-test, arm and release them exactly like rows; a key
activation presses its Button, which injects the character into the focused
field. Submit hands the raw text to `BlueprintRuntime.submit_menu_text`, which
applies the row-token checks of `dispatch_menu`, drops whitespace-only or
over-long text, and emits one `BlueprintEvent` whose `value` is the string.
Empty text never leaves the headset; the host still trims, validates, and
echoes what it accepted. Host state keeps flowing while the wearer types
without disturbing the draft; the editor closes (discarding the draft) on
Cancel, Submit, when its row becomes unavailable/hidden, on disconnect/
replacement/suspension (token), or when the menu is closed by a source/mode
change. Menu contracts carry a `kind` (`toggle`/`select`/`text`, derived from
the spec: an `options` binding means select, a string event means text) in
Python, Rust and XR, so a shared `item_key` can never merge a text row with a
toggle or choose-one row.
`python/examples/blueprint.py` declares one; `cicd/10_blueprint_text_input.sh`
runs the round trip against a live host on a headset.
Compatibility: the APK advertises `blueprint_text_input_v1`, and the bridge
gates `text_input` exactly like `controller_haptic` (see below): peers whose
Hello lacks the capability receive the other components and shared state keys,
with only `text_input` rows and their exclusive keys removed. Older APKs would
otherwise drop the unknown row and, due to a since-fixed Session bug (it handed
the runtime the stripped Blueprint), reject every following `BlueprintState`
with "not bound". Hosts that need the prompt should check
`SessionStats.peer_capabilities` for `blueprint_text_input_v1` and offer
another input path when it is absent.

`input_binding` declares a bounded `dual_trigger_hold` gesture and an action.
XR requires both physical controllers,
press/release hysteresis, continuous samples, and a fresh release baseline after
activation, tracking loss, pause, or a frame gap. Both triggers must be released
before another completed hold can trigger. While the chord owns input, pending
ray clicks are canceled (not released over a button), and controller command
inputs are neutralized. No hold timing is inferred from network packets.

A completed hold emits a fresh opaque string request ID in `BlueprintEvent.value`.
The host echoes it in the `acknowledged_request` binding and publishes `success`
and `required` in the same state update. Only a current, matched, successful ack
with `required=false` produces confirmation vibration on both controllers.
Failures/timeouts use error feedback and retain an uncertain/reset-required
state. Replayed, late or post-disconnect acknowledgements cannot confirm a new
request. This input-binding acknowledgement uses fixed local haptic presets.
Independent host feedback uses the separately capability-gated `controller_haptic`
primitive described below. `target_component` optionally names
the associated model, gating input until its asset is ready and selecting the
local recenter target.
A recognized hold that is not currently available is rejected locally with error
feedback and menu status; it does not send a request or give success vibration.

The `whole-body-control` examples do not declare this trigger binding: ScaleBFM
and SONIC share a host-side, UI-filtered `XrFrame` gamepad mapping. ABXY resets,
left-stick click cycles LOCOMOTION/VR/BODY, sticks send velocity commands in the
first two modes, and triggers/grips control articulated hands when present
(no-op on ScaleBFM's default 29-DoF model). Status is a
controller-attached Blueprint label. Buttons require a fresh release baseline
after tracking loss; reset does not re-arm a held chord. This changes example
interaction only, not the generic `input_binding` protocol or its ack behavior.

Recenter is a translation-only local view offset computed from the model's
actual current root and the head's horizontal forward direction (default 2 m).
It preserves heading, joint pose and ground height. It neither sends robot
commands nor mutates host `base_pose`, remains world-locked as the head moves,
and is retained when subsequent robot states arrive. It is cleared with the
robot Blueprint/session, not applied to the system menu or its lamps.

## SDK Ownership

`rust/crates/operator` is the authoritative publisher implementation. It owns
Blueprint and state validation, patch merging, sequence allocation, descriptor
capability injection, adapter-envelope serialization, and inbound event
validation. `teleop-protocol` provides the internal wire data types; robot
integrations should depend on the public `operator` facade instead of
reimplementing those behaviors.

The three language surfaces share that core:

- Rust uses `operator_xr::BlueprintPublisher` directly;
- Python `XrSession.blueprint` and `HostedBlueprint` call it through
  `pyoperator-native`;
- C++ uses the `liboperator` C ABI and the RAII wrapper in
  `cpp/liboperator/include/operator/operator.hpp`.

Python dataclasses and C++ JSON builders remain language-level authoring
ergonomics. The Rust core is the final authority before any descriptor,
Blueprint, state, or event enters the adapter protocol. This keeps embedded
Python, hosted Python, and native robot adapters behaviorally identical.

## Runtime Boundary

`BlueprintRuntime` is a reusable XR host under `xr/scripts/blueprint/`. It
accepts only validated `Blueprint` and `BlueprintState` dictionaries and emits:

- `event_emitted` for interactions that must return to the host;
- `external_view_changed` for primitives implemented by an owning mode rather
  than by a new scene node, such as `video_panel`.

The runtime receives XR origin, camera, controller, and hand-tracking providers
through `configure()`. It does not open sockets, inspect robot descriptors, or
send control commands. A mode adapter is responsible for:

1. forwarding Blueprint messages from its transport to the runtime;
2. forwarding runtime events back to that transport;
3. mapping external-view primitives to mode-owned views;
4. suspending or clearing the runtime with the mode lifecycle.

Outside Robot Teleop currently implements that adapter in
`xr/scripts/app/modes/teleop_controller.gd`. A future VR or Realtime Feed
integration should reuse `BlueprintRuntime` and provide its own external-view
mapping instead of adding mode checks to the runtime.

## Compatibility Negotiation

Blueprint is enabled when the host and the headset both speak the major
contract `blueprint_v1`; the generated spec digest is diagnostic only:

- the host descriptor advertises `blueprint_v1=true` and
  `blueprint_spec_sha256=<digest>`;
- the headset `Hello.capabilities` advertises `blueprint_v1`,
  `blueprint_v1@sha256:<digest>`, and the frozen 0.2.x digest that published
  0.2 bridges still require;
- `xr-bridge` and the headset enable Blueprint on `blueprint_v1` alone and only
  log a digest difference.

Within `blueprint_v1` the spec only grows: new primitives, optional
properties, and bindings. Each consumer drops entries its spec does not define
(`Blueprint::retain_supported` when the bridge receives an adapter Blueprint,
`BlueprintContract.parse_blueprint` on the headset), logs them, and skips state
keys only those dropped bindings used. Everything else in the Blueprint keeps
working, so hosts, bridges, and APKs of different 1.x releases interoperate.
Renaming or removing a primitive, property, or binding, changing a value
contract, or making a field required is a breaking change: it needs a new
`blueprint_v2` contract and a major release.

The hosted Python adapter adds these descriptor capabilities only when a
`HostedBlueprint` publisher is attached. Without `blueprint_v1` on either side,
Blueprint is off while control, telemetry, and video transport stay available.

## Data Flow And Performance

Blueprint definitions are structural and expected to change rarely. State uses
complete latest-wins snapshots: Rust `watch` channels and the hosted Python
wrapper around the same Rust publisher coalesce superseded updates instead of
building an unbounded queue.
A snapshot may omit a bound value to use the component's property/default
fallback, but every key it does publish must be declared by at least one
component binding and satisfy that generated value contract. Binding typos
therefore fail visibly instead of silently leaving UI on its default state.
Events remain ordered and bounded.

Video transport is independent. Declaring or hiding `video_panel` changes only
the existing view's visibility and options; packet receive, decode, texture
upload, and frame cadence continue unchanged. The per-frame Blueprint work is
limited to primitives attached to moving XR anchors and local hand interaction.
The optional `status_state`, `status_text`, and `system_performance_text`
bindings decorate that mode-owned video view without giving the Blueprint
runtime knowledge of application-specific IDs. Whether video and performance
diagnostics are visible remains a headset-local Settings preference; robot state
supplies content, not the user's diagnostic preference.

`robot_model` may describe either an articulated model or a rigid scene object.
A rigid asset declares an empty `joint_names`/`joints` list and is updated using
only its required `base_pose` and `sample` bindings. This lets a host publish
dynamic props without inventing dummy joints or shipping executable scenes.

## Version 1 Primitives

The canonical spec currently defines `audio_cue`, `controller_haptic`, `controller_model`, `hand_model`, `robot_model`, `ground_grid`, `model_lighting`, `label`, `status_lamp`, `path`, `marker`, `menu_item`, `menu_action`, `menu_select`, `text_input`, `palm_menu`, `controller_menu`, `input_binding`,
`countdown`, `hand_joystick`, `fingertip_tactile`, `video_panel`, `controller_help`, `control_frame`,
`operation_trajectory`, and `dense_map`. Consult `specs/blueprint/v1.json` for the authoritative
property, binding, anchor, event, and constraint definitions; prose documents
must not duplicate those tables as normative definitions.

### Peer capability gating

A primitive may declare an optional `peer_capability` in the spec
(`controller_haptic` → `blueprint_controller_haptic_v1`; `countdown`,
`menu_action`, `hand_joystick` → `blueprint_hand_ops_v1`). The headset
advertises the capabilities it implements in `Hello.capabilities`. Per
connection, `xr-bridge` removes every component whose primitive's capability
the current peer did not advertise from the initial and every later outgoing
Blueprint, and drops from each outgoing `BlueprintState` the keys bound **only**
by removed components; keys shared with any retained component stay
(`Blueprint::retain_peer_supported` / `peer_unsupported_state_keys` in
`teleop-protocol`). A new gated primitive needs only the spec field, no bridge
change. Hosts decide which path to use from the actual peer Hello exposed as
`SessionStats.peer_capabilities` (Rust/Python; C++ session stats JSON).
Local validation, the spec hash and `Blueprint::retain_supported` only describe
this SDK build and are never a peer-support query.

## Bare-hand operation: countdown, menu_action, hand_joystick, menu ack, peer capability gating

These additions let an operator run data collection with bare hands. The spec
and the generated reference (`docs/blueprint/components/{countdown,menu_action,hand_joystick}.md`)
are normative for fields; the behaviour below is the runtime contract.

- **Gating.** All three primitives require `blueprint_hand_ops_v1` (see above):
  old APKs never receive them. The optional `order`, `text`/`title`/`detail`
  and `ack_*` additions on `menu_item`, `palm_menu`, `controller_menu` and
  `menu_select` are plain v1 growth: old APKs drop them and show static text
  without acknowledgement feedback. Hosts without the capability must keep the
  controller path and must not depend on a bare-hand STOP row; the physical
  e-stop and controllers remain independent channels.
- **`menu_action`.** A momentary `system_menu` row, shown in both the palm menu
  (index-finger touch) and the controller menu (ray). Each press emits one
  `BlueprintEvent` whose string `value` is the `intent` binding shown at press
  time (`""` when unbound). Controller presses retain a snapshot of the row
  until release, so a host update cannot change the intent/value of a held
  press; hosts must reject a stale intent rather than perform
  the opposite action (a STOP handler may ignore it). No event is sent while the
  row is unavailable, hidden, within the re-layout lock, suspended or across a
  connection change. `timestamp_ns` is headset `godot_ticks_ns`, the domain of
  `xr_state.timestamp_ns`. `style` is `normal`/`primary`/`danger`; the first
  visible danger row is pinned full-width at a fixed position above the robot
  rows, which are ordered by `(order, declaration order)` in a two-column grid.
  Rows whose position changed are locked briefly after a layout change; the
  pinned danger row never is. Panel resizing applies the corresponding anchor
  translation immediately, keeping the danger row fixed while the tracking
  pose continues to follow the palm/controller smoothly.
- **Acknowledgement.** Every `system_menu` row may bind `ack_sequence`,
  `ack_result` (`accepted`/`rejected`/`deferred`) and `ack_text`. A row shows
  feedback only when `ack_sequence` equals the `BlueprintEvent.sequence` that
  row last emitted, so rows may share one key set (recommended
  `ui.ack.sequence`/`ui.ack.result`/`ui.ack.text`). Hosts publish the ack in the
  same snapshot as the state change it causes; `deferred` means a longer flow
  (e.g. a countdown) took over. Disconnect, Blueprint replacement and
  suspension clear pending acks. `input_binding` keeps its own
  `acknowledged_request` protocol.
- **`countdown`.** Singleton, head-locked, above the system menu, no input
  capture and no events. The host owns the deadline on its own clock and, while
  `active`, publishes `remaining_ms` with a new `sample` token at ≥10 Hz; the
  headset extrapolates from each sample's receipt time and holds at 0 until
  `active=false`. It never acts on reaching 0. It hides in the same frame when
  inactive, stale beyond `stale_after_ms`, invalid, hidden, suspended,
  disconnected or replaced. Samples received while hidden/suspended are
  consumed without display; resuming waits for a sample received after resume,
  so cached state cannot acquire a new receipt time. An `outcome`
  (`started`/`cancelled`) arriving with
  `active=false` and a new sample briefly shows `outcome_text`. This is a
  bounded exception to "no robot messages in a head-locked HUD".
- **`hand_joystick`.** Render-only feedback for a host-computed fist joystick.
  `origin`, `displacement` and `frame` are in the `xr_state.hands` space
  (metres, Y up) and the component transform stays identity; `axes` is the
  host's normalized `[right, forward]` output. Fist detection, origin, dead zone
  and saturation are host-owned; the headset infers nothing from hand joints.
  It hides when inactive, stale beyond `stale_after_ms`, invalid, after an
  origin/reference-space change until a newer sample, when suspended or
  disconnected.
- **UI capture.** New APKs also report which hands the menu is using in
  `xr_state.ui_capture` (capability `xr_state_ui_capture_v1`; see
  [wire protocol](wire-protocol.md)) so hosts can freeze arm following or trim
  recordings to before the menu appeared.

## Host-triggered Controller Feedback

`controller_haptic` is a world Node3D with no geometry, collision or input
interception. The canonical spec and generated component reference define its
side, bounded parameters and required integer `pulse` refresh token. Tokens are
restricted to the exact JSON double range ±(2**53−1). Each new instance's first
valid value is silent; observed changes submit once with that same snapshot's
latest parameters. Parameter-only changes never emit. Disabled, hidden,
suspended, unbound, untracked and gesture samples consume tokens without replay.

Each eligible change calls existing `Haptics.pulse` with duration converted
from milliseconds to seconds. Same-side submissions immediately replace active
OpenXR output; Blueprint array order determines the last eligible winner. There
is no periodic scheduler, event queue or catch-up. Both sides are independent.
Every accepted Blueprint, including identical ID/revision resend, deliberately
rebuilds instances. Clear/removal/recreation/disconnect/host or connection
change resets to a fresh silent baseline; already submitted bounded hardware
output may finish. Existing UI haptic calls and gates stay unchanged.

The APK advertises `blueprint_controller_haptic_v1` alongside
`blueprint_pause_ghost_v1`. The bridge exposes the actual connected Hello via
`SessionStats.peer_capabilities` in Rust and Python (and session stats JSON in
C++). Offline/replaced/restarted connections cannot inherit an earlier peer's
capabilities. The bridge applies the generic spec-driven
[peer capability gating](#peer-capability-gating) per connection: peers lacking
`blueprint_controller_haptic_v1` receive other components plus all shared state
keys, with only haptics and their exclusive keys removed. The Session-to-Runtime boundary retains the original
validated declaration so two parsing passes do not lose unknown-only key
metadata. Spec hash differences remain diagnostic; local `retain_supported`
is never a peer-support query. Pause ghosts and legacy line selection remain
independent. See [SDK usage and examples](../../docs/sdk/controller_haptic.md).
Physical left/right replacement and tactile acceptance still require a real
headset and wearer; software checks do not establish those results.

## Host-triggered Short Audio

`audio_cue` has independent real-Hello capability `blueprint_audio_cue_v1`.
It uses the same per-connection projection as haptics, retaining shared keys and
other components. A complete accepted state carries a bounded `pulse`/`notes`
batch; invalid snapshots reject atomically. Every fresh Blueprint generation
starts with a silent baseline, while valid but muted/inactive triggers consume
their tokens without replay.

All declarations in the robot-owned runtime share one non-overlapping playback
channel, with the last eligible changed declaration winning. The system-owned
Blueprint is fixed locally and declares no audio channel; remote declarations
cannot enter that scope or allocate additional audio queues. One synthesized PCM
buffer contains up to four 80 ms notes separated by 20 ms gaps (380 ms total);
there are no per-note timers or deferred batches. Observable scheduling/mixer
deadline misses drop audio instead of catching up. A persistent headset-local
mute always wins over host enabled/volume. Focus, known head validity, lifecycle
and reference-space invalidation can stop playback; no controller is required.
UI/recording sounds and independent left/right haptic gates keep their behavior.

Only the host decides matching tolerances, simultaneous point counts, the
existing hold window and resume. The APK never infers a robot state that was
not received. See [SDK usage, timing limits and runnable hosts](../../docs/sdk/audio_cue.md)
and the [generated reference](../../docs/blueprint/components/audio_cue.md).
Software verification does not establish device audio clarity or output latency.

## Historical Input-device Models

The implementation candidate adds render-only `controller_model` and
`hand_model` for HoloMotion pause ghosts. Device acceptance and formal
release remain pending under Conductor Issue
`d497a587-18ae-4ae5-b5c3-95bf99db5b62`. PICO USB, the independent status
bar, and historical unified-SDK artifacts remain separate work.

These are APK-owned **input-device** assets, not robot assets. Outside Robot
`robot_model` remains host-owned under `AGENTS.md`. The host supplies
historical state and visibility, with no input-model GLB server, skeleton asset
or calibration offset. Matching, resume, robot control, safety unlock, deadman,
and recording are host responsibilities, never renderer events.

### Controller Selection and Pose Adaptation

Both primitives are world-only, non-singletons, and permit same-side multiple
instances. Their schema, ranges and exact array lengths are canonical in
`specs/blueprint/v1.json`; the generated reference documents their builders.
Each view owns its target, shown pose, materials, model instance and copied pose
relation. No current tracker drives its historical visual.

Stable controller model IDs are `pico_4`, `pico_4_ultra`, `quest_2`,
`quest_3`, `quest_3s`, `quest_pro`, and `generic`. Explicit model
selection wins. Auto selects from a nonempty bound pause-time OpenXR profile,
otherwise that side's current runtime profile at target capture. Missing or
unknown profiles select the offline generic mesh. The canonical asset mapping
and immutable source hashes are in `xr/assets/blueprint_input/manifest.json`:

| OpenXR interaction profile | Auto model |
| --- | --- |
| `/interaction_profiles/bytedance/pico4_controller` | `pico_4` |
| `/interaction_profiles/bytedance/pico4s_controller` | `pico_4_ultra` |
| `/interaction_profiles/oculus/touch_controller` | `quest_2` |
| `/interaction_profiles/meta/touch_controller_plus` | `quest_3` |
| `/interaction_profiles/facebook/touch_controller_pro` | `quest_pro` |
| other/empty | `generic` |

WebXR asset IDs are separate from those paths. The Oculus path also covers
other Touch generations; the Plus path cannot distinguish Quest 3/3S. Use an
explicit model for known hardware. Explicit/captured-profile mismatches preserve
the requested model and report `approximate_model_profile_mismatch`; an
unknown model ID is rejected, not silently replaced.

Bound controller pose is exactly the corresponding `xr_state.controllers`
pose: metres and `x y z qx qy qz qw` in scene world. The static export path is
`TrackingProvider.get_controller_pose()` →
`XrTrackingSource` → `XrStateSink`. It reads the teleop scene's controller
`global_transform`, with short-lived pose caching on loss. The new
`get_controller_model_sample()` deliberately bypasses that cache: it reads
reported and grip poses from the same side's tracker without yielding, checks
both tracking states/confidences, and uses the actual controller node's
`pose` action, not the separately selected UI pointer.

```text
D = inverse(T_reported_runtime) * T_grip_runtime
T_scene_model = T_component * T_bound_pose * D * T_imported_asset
```

The reported/grip transforms both use `XRPose.get_adjusted_transform()`.
Reference-frame and scale adjustment therefore use the same frame and space;
no extra XROrigin is applied to the bound world pose. The user-supplied
aim-based equation is the special case where the reported action is aim.
`default_pose` is bound to aim paths in the current PICO/Quest action map,
but the effective runtime relationship still needs device verification.
[Lesson 006](../lessons/006-pico4-ultra-controller-profile-and-pose-fallback.md)
records Ultra's historical default/grip-only result, not a current PICO 4
registration result.

A Blueprint generation's context caches only valid paired relations by
side/profile, records reported action and tracker identity, and logs first
capture as `[BlueprintGhost]`. A reported-action change invalidates the
generation. Tracker replacement clears that side's reusable relations. Existing
instances retain their copied historical relation across live hand motion,
profile changes and tracking loss. Previously observed profiles can be reused
only within that Blueprint generation and tracker identity; disconnect,
replacement and space invalidation discard reusable relations.

No valid relation means `approximate_reported_origin`: the offline geometry
is placed at the bound reported pose, with a warning. Generic geometry is
always marked `approximate_generic_geometry`, even if a relative transform
exists. These states do not claim grip/visual registration. A static target
never recaptures a relation or swaps meshes just because live tracking changes.
A subsequent changed target may acquire a valid relation; a new Blueprint
generation always starts fresh. Runtime relation status establishes the
mathematical adapter source, not that a device has passed visual acceptance.

### Historical Skinned Hands and Coordinate Spaces

The 182 values encode 26 spatial poses, not parent-local transforms:

| Indices | OpenXR joints, in order |
| --- | --- |
| 0, 1 | palm, wrist |
| 2–5 | thumb metacarpal, proximal, distal, tip |
| 6–10 | index metacarpal, proximal, intermediate, distal, tip |
| 11–15 | middle metacarpal, proximal, intermediate, distal, tip |
| 16–20 | ring metacarpal, proximal, intermediate, distal, tip |
| 21–25 | little metacarpal, proximal, intermediate, distal, tip |

`TrackingProvider.get_hand_joints()` exports XRHandTracker's spatial
transforms. In Godot 4.5.1 OpenXR these positions are in the play space,
and orientations have a Humanoid bone-axis adjustment. This detail follows
the [pinned Godot source](https://github.com/godotengine/godot/blob/f62fdbde15035c5576dad93e586201f4d41ef0cb/modules/openxr/extensions/openxr_hand_tracking_extension.cpp);
it is not inferred from the frame's historical `godot_world` label.

The APK applies origin/reference/scale once to these spatial joints,
undoes the Humanoid adjustment for the WebXR skin, and computes each mapped
bone pose relative to its actual imported parent. The 25 skin joints retain
their original inverse bind matrices; palm roots the independent mesh wrapper.
Imported transforms, units and handedness stay inside the APK.

```text
S = T_XROrigin * T_reference_frame * Scale(world_scale)
T_scene_joint[i] = T_component * S * T_bound_joint[i]
R_skin_joint[i] = R_bound_joint[i] * inverse(R_Godot_Humanoid_adjustment)
T_bone_local = inverse(T_parent_target) * T_joint_target
```

Controller and hand raw arrays thus preserve their respective actual
`xr_state` meanings; the host must not pre-apply origin/axis adjustments.
Identity component transforms reproduce those meanings; a nonidentity
component transform left-multiplies them. No live XRHandModifier3D is attached,
and the system real-hand tracker is never modified.

There is no ghost validity mask. Capture only 26 ordered joints with valid
positions **and** orientations. The sink now marks an orientation-invalid
tracked joint's pose invalid, rather than exposing its fallback identity as a
valid pose. `python/examples/pause_ghost.py::valid_hand_snapshot` illustrates
complete-snapshot extraction. Until one exists, publish visible=false and omit
the joint binding; never zero-pad to length 182. Keep a valid pause snapshot
through subsequent live tracking loss.

### Rendering, Smoothing, and Lifetime

Opacity defaults to 0.4 in 0..1. Missing color is white. Original texture RGB
is multiplied by material RGB and bound color RGB; final alpha is texture alpha
times material alpha times color alpha times opacity. Per-instance materials
are unshaded/translucent, do not write depth or cast shadows, retain depth
testing, and render at priority -100 before ordinary transparent UI. The model
nodes have no collision or input/ray handlers. Real-controller/hand/UI ordering
and passthrough occlusion still require target-device visual evidence.

Smoothing uses a 40 ms exponential time constant by default, configurable
0..1000 ms. Every render frame applies position lerp and shortest-arc quaternion
slerp with `1-exp(-delta/time_constant)`. Zero disables it, and the first
valid sample snaps directly to its target. Strict pose-array validation rejects
incorrect lengths, nonfinite values, values exceeding the float-safe 100000
magnitude bound, and quaternion squared norm below 1e-12. Invalid state updates
leave previous valid publisher/runtime targets intact.

Unchanged/deduplicated historical values never expire. There is no sample token
or stale timer. Hidden/suspended instances retain their own valid target;
replacement/clear/disconnect destroys it. A change to XROrigin, reference frame,
world scale, reported action, an OpenXR recenter notification, or local robot
recenter invalidates all ghost targets and reusable relations. They stay hidden
until the host republishes a new Blueprint revision and snapshots in the new
coordinate space. Unchanged stale packets cannot revive invalidated targets.
This conservative rebuild rule is required because the existing pose/joints
bindings carry no coordinate-generation identifier.

### Compatibility and Holodeploy Handoff

The APK advertises the dedicated `blueprint_pause_ghost_v1` capability.
Spec digest differences remain diagnostic and do not disable `blueprint_v1`.
Local `retain_supported` cannot establish remote APK support. Unknown-type
pruning still removes only keys used exclusively by dropped bindings; shared
keys and other components remain intact.

The executable host example provides explicit modes `lines`, `models`,
`off`, plus conservative `auto`. Auto needs the actual peer Hello capability
list to choose models; absent that evidence it chooses lines. A peer without
`blueprint_v1` gets off. The current Rust/Python session exposes this through
`stats.peer_capabilities`. Integrations whose session surface does not expose
peer Hello must default to lines, or explicitly configure models after
verifying/pinning the installed APK. Do not infer support from SDK version,
local retained components, or hash equality/difference.

The downstream `contracts/operator_blueprint.md` "Pause ghost" section must
use this handoff when holodeploy migrates, after supporting SDK/APK delivery:

- IDs: `pause.<side>.controller`, `pause.<side>.hand`, or legacy
  `pause.<side>.lines`. Bind `pause.<side>.pose`, `profile`, `joints`,
  `visible`, and shared `pause.color`; lines use `pause.<side>.line_points`.
- Capture pose plus full profile together at pause, or a complete valid hand
  snapshot in the index order above. Render historical values while the host
  performs its own matching. Publish visible=false after resume.
- Resolve the explicit compatibility mode before building the Blueprint.
  Switching controller/hand or compatibility mode replaces the Blueprint with
  a higher revision. Recenter/space changes require a new revision and snapshot.
  Retain lines for old APKs; no Blueprint capability means no ghost UI.
- Pin this feature's immutable candidate/release source and APK artifacts.
  Candidate validation and formal release are separate. Only after migration
  remove this temporary ghost scheme's GLB conversion, HTTP model port and
  offset config; preserve other `robot_model` uses.

This change does not edit holodeploy or send a downstream task/message.
Its previously audited main advanced from
`0b8b9e5e6e73555a93fccbf4fb3ff434d4c96cc5` to
`c19d351182ba682a821b1db3c76dabd39a4d5872`; that checkout still lacked
"Pause ghost". Other maintenance branches were not inspected.

### Validation and Asset Provenance

The offline bundle copies original
[WebXR input-profiles assets](https://github.com/immersive-web/webxr-input-profiles/tree/main/packages/assets)
at revision `f4992299601614adbfefd398dc8e281556bb7444`, including left/right
meshes for every model and generic skinned hands. The bundle includes its MIT
license and per-file source/SHA256 manifest. Reproduce with
`scripts/import_blueprint_input_models.py --source <pinned-checkout>`;
`--check` verifies all 16 assets and license without network.

Host contract tests cover both builders, multi-instance/shared keys,
length/finite/quaternion rejection, publisher rollback, snapshot extraction,
and the explicit compatibility matrix. The existing headset
`blueprint.runtime` case additionally exercises all bundled models, bound
profile precedence, independent smoothing, static persistence, skin/bone
mapping, visibility, and coordinate invalidation. These deterministic checks
are not measured runtime registration tests.

Required implementation gates remain spec/docs generator checks, Python
Blueprint/docs tests, `cargo test -p operator-xr`, liboperator CMake/CTest,
XR feature/test-manifest validators, and strict PICO/Quest export logs.
The separate PICO 4 (priority), Ultra, Quest 2/3/3S/Pro worn-device checklist
must record device/OS/runtime/profile/effective actions, pause→alignment→host
resume, near-field left/right alignment under rotation/translation, controller↔
hand switching, hand poses, long static pauses, and real-device/UI/passthrough
occlusion. Neither screenshots nor host tests alone prove registration.
No device result is implied by a successful export.

The candidate source pin, SDK/APK artifacts, hashes, strict export logs, executed
host checks and outstanding device matrix are recorded in
[the candidate verification manifest](blueprint-pause-ghost-verification.json).

The runnable host acceptance helper is
`python/examples/pause_ghost_live.py` (use the candidate wheel's Python).
For the pinned supporting APK, run:

```bash
python python/examples/pause_ghost_live.py --compat models --log /tmp/pause-ghost.jsonl
```

It defaults to explicit legacy `lines` mode when `--compat` is omitted;
`models` is the operator's assertion about the installed APK, not a peer
capability query. Connect in Outside Robot, then type `capture` to freeze both
sides, `follow` for approximately 15 Hz updates, `freeze` to capture a new
static target, `blue`/`green`/`red` to change tint, and `hide`/`show`.
`hands` and `controllers` clear the previous Blueprint before switching;
`clear` removes it. A capture replaces both sides, and a side without a
complete valid sample stays hidden. New samples must be connected, from the
current connection generation, and no older than 250 ms; frozen targets do not
have this timeout. Disconnect/connection changes clear the helper's snapshots.
After recenter, use `clear` and capture again rather than restoring old-space
coordinates. The log is created exclusively and includes the SDK/spec versions,
bound values, profiles, coordinate space, headset time and host receipt cursor.
It sends no robot, matching, resume, deadman or recording commands. Save device
identity, OS/runtime, installed APK hash, logcat pose diagnostics and wearable
visual evidence separately; helper/host tests do not establish device coverage.
This helper is a later source-only addition; the immutable candidate artifacts
above remain pinned to `84da5c2`.

## Navigation Overlays: Path, Marker, and Dense Map

`path` and `marker` let a host such as a navigation service draw a route and
its goals. `path` is a world-anchored polyline in the component's local XR
frame (metres, Y up). `points` is a flat `[x0, y0, z0, x1, ...]` array bounded
by the spec's `max_length` (2048 points); a trailing partial point is ignored
with a warning. The headset draws a constant-width unshaded tube, rebuilding
the mesh only when the points change; `closed` joins the last point to the first.

`marker` is a `sphere`, `ring`, `arrow`, or `pin` of `size` metres with optional
text. Its optional `position` binding offsets it within the component frame, so
a moving goal needs no new revision. The contract language has no enums:
authoring helpers reject unknown shapes and the headset falls back to a sphere
with one warning. An arrow starts at the point and points along local -Z; a
pin's tip is at the point. `pulse` animates scale only while visible.

`dense_map` is a singleton external view. Its point-cloud content never travels
through Blueprint: it arrives on the host's `media_down` result stream (dense
map chunks and map transform). Blueprint only gates visibility and presentation.
`display` is `world` (the cloud rendered 1:1 at the host-supplied map transform)
or `minimap` (a `scale`d preview `distance` metres ahead of and
`height_below_head` metres below the viewer, keeping the map's heading). The
owning mode maps it onto `scripts/components/views/dense_map_view.gd` and
treats unknown values as `world`. In Teleop the view is mounted under the
external view and pulls results from the session's own `media` result port, so
the same component serves a host session and an ingest session.

## Robot Presentation: Ground and Lighting

The host can declare `ground_grid` and `model_lighting` alongside a model. These
are ordinary world-anchored Blueprint components, not implicit Teleop scenery.
Both support visible bindings and user visibility overrides, and are hidden on
suspension and destroyed with their Blueprint on disconnect/replacement.

`ground_grid` is a finite transparent XZ plane with metre-based size, spacing,
and line width, independently colored minor/major lines, derivative antialiasing,
and fading edges. It has no collider and does not change simulation contacts.
Its shader is shipped client code; the host sends only validated parameters.
The optional `placement_target` identifies a component whose **local recenter
offset** is shared by the grid (an absent target has zero offset). It does not
copy the model's animated base pose. The host sets ground height and initial
offset through the grid's transform, so walking/jumping does not move the floor,
while explicitly recentering the robot moves the grid with the display.

`model_lighting` is a singleton key/fill directional-light rig with bounded
energies, separate colors, and optional energy bindings. The component rotation
rotates both default light directions; translation has no lighting effect.
Two shadow-free lights reveal the robot's shape without shadow-map cost. Layer
20 is reserved for Blueprint robot-model lighting: imported model geometry adds
that bit to its existing camera-visible layers, and these lights cull everything
else. They do not change materials, exposure, WorldEnvironment, passthrough,
controller UI, or Inside Robot. The unshaded ground grid needs no lighting.

## Render-only Robot Models

`robot_model` displays a **robot/host-owned model**, never an APK-bundled robot.
`scripts/make-robot/` is exclusively for Inside Robot. Outside applications do
not run it, import it, or read `xr/assets/robots/` or bundled joint tables.
Adding a new Outside robot requires no headset rebuild once its asset profile
is supported. This renderer does not start Inside Robot, a retargeter, or physics.

The host declares `asset_sha256`, `asset_size`, `asset_port`, and a complete
ordered `joint_names` list. The connected transport supplies the peer hostname;
Blueprint cannot supply a different host or an arbitrary URL/path. XR downloads
`http://<connected-peer>:<asset_port>/blueprint-assets/<sha256>.glb` asynchronously,
with redirects and compression disabled, a timeout, and a 64 MiB response cap.
Exact length and SHA-256 are verified before import. A content-addressed cache
under `user://blueprint_robot_assets/` is reverified on reuse, atomically written,
and bounded to 256 MiB; oldest entries are evicted. Disconnect/replacement frees
the consumer and cancels pending HTTP. Hashes provide integrity, not peer
authentication: this HTTP service shares the robot protocol's trusted-LAN
boundary. `RobotAssetServer` exposes only registered immutable bytes, never a
filesystem directory. Static asset traffic is separate from high-rate state.

The initial asset profile is self-contained GLB 2.0 with triangle meshes and
solid PBR colors. It rejects external/data URIs, textures, animations, skins,
cameras, glTF extensions, and unknown resource fields before runtime GLTF import.
Budgets include 512 nodes, 256 movable joints, 3 million mesh vertices, 9 million
indices (counted per primitive, even for shared accessors), and 2 MiB
of JSON. Missing or invalid models report errors, not an implicit built-in G1.

`extras.operator_robot` contains `schema: "operator.robot_asset.v1"`,
`coordinate_space: "xr_y_up"`, the glTF root-node index, and a `joints` array.
Node instances are charged again against the vertex/index render budgets, so
reusing binary data cannot create unbounded import or draw work.
Each joint specifies `name`, its glTF `node` index, `type` (`hinge` or `slide`),
unit `axis`, local `pivot`, and `reference` position. glTF supplies the rest
transforms and link hierarchy. Joint lists must match the Blueprint exactly;
node indices avoid ambiguity from imported/sanitized node names. Positions are
in radians (metres for sliders). Hinge motion is applied about the transmitted
pivot relative to the rest transform; the root receives the floating base pose.

`operator_xr.mujoco_asset.from_mujoco` exports this model directly from the host's
compiled MuJoCo model, including its real visual meshes, transforms, scalar
joint axes/pivots, and reference offsets. It has no Inside Robot dependency.
Current exporter support is one scalar joint per non-root body, one externally
driven root, and mesh, box, or sphere geoms in explicitly selected visual
groups (default 1). Box and sphere primitives are tessellated into the same
triangle-only GLB asset contract.

The base pose is `[x,y,z,qx,qy,qz,qw]`, relative to the component transform in
the XR Y-up coordinate system. The host publishes joints, base pose and sample
token together. A missing or stale sample hides the model; unrelated state
updates with the same token do not refresh it. The renderer rejects invalid
dimensions/non-finite transforms, normalizes nonzero quaternions, and smooths
joint/base motion locally. This is presentation smoothing, not robot control.
The latest state is retained while a model loads; asset arrival does not refresh
its tracking timestamp. A late model with stale state remains hidden.

Unlike low-rate status UI, robot state can update at policy frequency; latest-wins
snapshots still prevent unbounded queues. Structural definitions are not resent
per sample. The `wbc-sonic-scalebfm` project (outside this repository) demonstrates host ScaleBFM or SONIC +
MuJoCo with this component, returning actual simulated state rather than target
joint commands. The example shares session lifecycle, tracking validation and
presentation; each controller owns its point selection, calibration, policy
observations, model parameters and physics. The former standalone ScaleBFM
example has been consolidated into this implementation.


## Automatic choice dialogs

The node3d primitive choice_dialog creates a head-anchored composition-layer panel
with at most three immediate-choice buttons. It uses the shared controller/hand
interaction router, below the system menu, and never opens a desktop PopupMenu.
Visible state opens it automatically; no selection is preselected and only host
state closes it. Each event is a JSON string containing request_id (opaque host
identity), choice and an attempt token. The host must validate identity/choice
and commit the operation before hiding it. A click disables the buttons locally
until the exact event string is echoed as acknowledged_request, visibility or
request identity changes, or the acknowledgement timeout offers retry. Timeout
does not imply operation success. Pointer capture is cancelled on identity,
availability and visibility changes, including session suspension.

A stopped collection episode uses this primitive for success/save, failure/save,
and physical discard. The SDK primitive itself has no recording or robot control
authority; the host owns operation semantics and idempotency.
