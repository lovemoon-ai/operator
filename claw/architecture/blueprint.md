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
- property names, types, defaults, numeric ranges, and array length bounds;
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
request. The headset supplies bounded haptic presets; robot state cannot request
arbitrary vibration intensity or duration. `target_component` optionally names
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

The canonical spec currently defines `robot_model`, `ground_grid`, `model_lighting`, `label`, `status_lamp`, `path`, `marker`, `menu_item`, `menu_select`, `palm_menu`, `controller_menu`, `input_binding`,
`fingertip_tactile`, `video_panel`, `controller_help`, `control_frame`,
`operation_trajectory`, and `dense_map`. Consult `specs/blueprint/v1.json` for the authoritative
property, binding, anchor, event, and constraint definitions; prose documents
must not duplicate those tables as normative definitions.

## Pending: Pause Ghost Input-device Models

**Status: P1 / todo; requirement registration only (2026-10-26).**
Conductor Issue `d497a587-18ae-4ae5-b5c3-95bf99db5b62`
("[Feature] Blueprint 暂停姿态虚影：controller_model 与 hand_model（holodeploy）")
holds the full requested contract and acceptance criteria. This section records
work still required, not an available SDK/APK feature or a development,
installation, merge, or release claim. Manage it separately from PICO USB,
the independent status bar, and the historical unified-SDK delivery.

HoloMotion needs historical input-device ghosts for pause → operator alignment
→ host-decided resume. The proposed `controller_model` and `hand_model` are
render-only, APK-owned input-device presentation. The host sends Blueprint and
state, without device GLBs, an HTTP model port, skeleton assets, or calibration
offsets. Outside Robot `robot_model` assets remain host-owned under
`AGENTS.md`; this does not permit bundling external robot assets in the APK.
Matching, resume, robot control, safety unlock, deadman, and recording remain
outside these renderers.

### Requested Contract, Not Yet Implemented

Both primitives must support only `world`, be non-singletons, allow multiple
instances of the same side, and follow common Blueprint `visible` rules.
Each has `side=left|right`, `opacity` in 0..1 (requested default approximately
0.4), and an optional existing Blueprint `color` binding. The host supplies
light blue for pause and green/red for match status; the renderer makes no
matching decision.

- `controller_model`: `model=auto` or a stable explicit model identifier;
  `pose` is exactly seven finite numbers, `x y z qx qy qz qw`;
  optional `profile` is the full OpenXR interaction-profile path captured
  with that hand's pause snapshot. Explicit model selection takes precedence.
  In auto mode, a nonempty bound profile takes precedence over the current
  runtime profile for that side. Publish stable model IDs and an OpenXR-profile
  mapping; WebXR asset IDs are not OpenXR paths. Bundle left/right PICO 4,
  PICO 4 Ultra, Quest 2, Quest 3/3S, Quest Pro, and an offline generic fallback.
  Document explicit-model/runtime-profile mismatches without silently claiming
  exact registration for a substituted model.
- `hand_model`: `joints` is exactly 182 finite numbers (26 spatial poses,
  seven numbers each), in OpenXR `XR_HAND_JOINT` order, with palm=0 and
  wrist=1. Publish the complete remaining enumeration. These are spatial
  joint poses in the same space as `xr_state.hands`, not parent-local bone
  transforms. Bundle skinned left/right meshes; spheres, sticks, or lines alone
  do not satisfy the hand-model requirement. The APK owns space-to-bone-local,
  rest/bind-pose, and handedness adaptation.

Controller bound poses must preserve the corresponding
`xr_state.controllers` semantics: coordinate space, metres, quaternion order,
and actual reported pose action. Do not make the host switch to grip, add
offsets, or substitute the UI ray. With a grip-origin model, the user's requested
aim-based relationship is:

```text
T_world_model = T_bound_pose * (inverse(T_aim_runtime) * T_grip_runtime)
```

Verify the actual export path first. If the reported action is not aim, use
`inverse(T_reported_runtime) * T_grip_runtime`. Account for imported model
units, axes, and origin inside the APK. Relative transforms must come from the
same side, profile, reference space, and valid sampling instant. Define verified
relation caching/reuse boundaries and degradation for profile mismatch,
unavailable aim/grip, reconnect, and simultaneous historical instances from
different profiles. Preserve existing ghosts without making them follow the
live hand. Identity or a generic mesh is not proof of grip registration.

Ghost skeletons must consume their instance's historical joints independently.
Do not let the live tracker or a default `XRHandModifier3D` overwrite them,
or mutate the system's real-hand source. Since the input has no validity mask,
the integration contract must explain how to capture all 26 valid positions and
orientations, retain a valid historical snapshot, and use `visible=false` when
none exists; never pad invalid joints with zero poses.

### Rendering, State, and Lifecycle Requirements

Interpolate approximately 15 Hz host updates every rendered frame, independently
per instance. Specify `smoothing_ms` in schema/docstrings (suggested default
40, range 0..1000); zero disables smoothing. Use position interpolation and
shortest-arc quaternion interpolation, with the first valid sample placed
directly at its target. Reject wrong lengths, nonfinite values, and zero/invalid
quaternions without corrupting an existing valid instance.

A valid unchanged snapshot remains visible even when the host deduplicates
updates, a real hand moves, or live tracking temporarily disappears. Do not
copy `robot_model`'s `sample` refresh-token/`stale_after_ms` gate or demand
synthetic sample increments. Hiding, removal, Blueprint replacement/clear,
session suspension, disconnect, and host changes must clean up appropriately;
redisplay uses only that instance's valid target/interpolation state. Define
component-transform composition and reference-space/XROrigin handling, plus
snapshot invalidation/recreation after recenter, relocalization, or space changes.

Specify the optional color default, texture tinting, and final alpha/opacity
composition. Materials must be translucent, cast no shadows, write no depth
that occludes other elements, and have no collision/ray/input interception.
Validate actual ordering against system controllers, real-hand meshes, and UI,
and passthrough occlusion visually on each target device.

### Implementation and Compatibility Gates

Change the canonical `specs/blueprint/v1.json` and regenerate its digest and
Python/Rust/Godot consumers with `scripts/generate_blueprint_spec.py`. Add
public Python builders/docstrings; Rust/C++ continue through the public
Blueprint JSON entry point. Keep the existing wire protocol. In the same
implementation change, generate all `docs/blueprint/` references, per-type
Python examples and illustrations, and Rust/C++ compiled examples.

`retain_supported` filters against the **linked SDK's local spec**. It does
not query the connected APK. A new SDK retaining a ghost component cannot imply
that an older APK supports it or that a line fallback has been selected.
Provide and verify reliable support detection or an explicit compatibility
mode; a differing spec digest must not disable all of `blueprint_v1`.

Test new SDK/new APK, old SDK/new component candidates, new SDK/old APK, and
peers without `blueprint_v1`. Unknown-component pruning must remove state keys
used only by dropped bindings, preserve keys shared with retained components,
and keep unrelated components/state working. Old APKs prune by their own spec.
Holodeploy must retain its existing line ghosts for the appropriate legacy mode.

Candidate model assets may come from
[WebXR input-profiles assets](https://github.com/immersive-web/webxr-input-profiles/tree/main/packages/assets),
whose README describes MIT-licensed assets. Before delivery, verify every
left/right asset, record its fixed revision/hash, source and license, and record
import/origin adaptation in a manifest. Do not infer hardware generation solely
from a profile. The unknown-profile model must also work offline.
[Godot's XRHandModifier3D documentation](https://docs.godotengine.org/en/4.5/classes/class_xrhandmodifier3d.html)
describes live XRHandTracker-driven skeleton updates; historical instance
isolation requires an explicit implementation.

### Verification and Handoff Still Required

- Contract/behavior coverage: both sides and same-side multi-instance rendering,
  selection precedence and generic fallback, malformed samples, color/opacity,
  visibility, independent interpolation, 15 Hz updates, a fully static ghost
  beyond the existing robot-model stale timeout, replacement/clear, reconnect,
  source-mode switching, suspension, and recenter.
- Run spec/docs generators with `--check`, Blueprint schema/behavior tests,
  `python/tests/test_blueprint_docs.py`, `cargo test -p operator-xr`,
  liboperator CMake/CTest, and XR feature/test-manifest static validators.
  After XR script changes, run the relevant strict `make build-pico` /
  `make build-quest` exports and reject `SCRIPT ERROR`, `Parse Error`,
  and `Could not resolve class`. An emitted APK alone is insufficient.
- PICO 4 is the priority device. Validate PICO 4 Ultra and each Quest target
  separately and label uncovered devices. Exercise pause/alignment/host resume,
  left/right close alignment, translation/rotation and reported/aim/grip
  relationships, hand poses, controller↔hand switching, long static pauses,
  and nonocclusion of real devices/UI. Record model, OS/runtime, full profile,
  effective poses, APK origin/logs, and visual evidence. Screenshots or host
  tests alone cannot establish worn alignment. XR runtime tests run only on
  target headsets; desktop headless/fixtures do not replace them.
- Deliver full source SHA, SDK version and immutable consumption pins/artifacts,
  spec digest, APK path/version/versionCode/SHA256, model manifest, strict
  export logs, and executed/unexecuted tests. Separate candidate SDK artifacts
  from formal release, and PICO passes from untested Quest coverage. Old
  unified-SDK archives are not this feature's release artifacts.
- After a supporting SDK release and required APK are available, holodeploy
  upgrades its vendored SDK and adds `contracts/operator_blueprint.md` →
  "Pause ghost": component IDs/state keys, coordinates and full joint order,
  pause snapshots/profile binding, hide-on-resume, compatibility selection,
  and version policy. Only then remove this temporary ghost scheme's GLB
  conversion, HTTP port, and offsets; preserve other `robot_model` uses and
  legacy line fallback. This registration sends no downstream task/message.

### Read-only Evidence and Limits (2026-10-26)

The registration was rechecked against Operator
`7a932917b0b6ffb249c337e4b7f9ff6d7f33ebd2`. Canonical spec, Python builders,
and `BlueprintRuntime.NODE_IMPLEMENTATIONS` contain neither primitive.
`rust/crates/teleop-protocol/src/blueprint.rs` implements local-spec
`retain_supported`, and `xr/scripts/contracts/blueprint/blueprint_contract.gd`
implements headset-side unknown-field pruning.
`robot_model_view.gd` uses 40 ms smoothing, a 500 ms default stale timeout,
and sample-token freshness, so it cannot be reused unchanged for static ghosts.

The static controller path is
`xr/scripts/xr/tracking_provider.gd` →
`xr/scripts/components/sources/xr_tracking_source.gd` →
`xr/scripts/components/sinks/xr_state_sink.gd`: controller pose comes from
`XRController3D.global_transform`, with short-lived cached-pose reuse; the source
passes pose/profile and the sink serializes them. Hands read 26 XRHandTracker
joint transforms. This does not establish identical controller/hand reference
spaces after an origin offset, or a valid simultaneous reported/aim/grip sample.
The source/sink's frame timestamp alone cannot prove that a cached pose and a
fresh pose were sampled together.

`xr/openxr_action_map.tres` binds `default_pose` to aim paths for the PICO
and Quest controller profiles and also declares aim/grip actions. PICO 4 uses
`/interaction_profiles/bytedance/pico4_controller`; Ultra uses
`/interaction_profiles/bytedance/pico4s_controller`.
[Lesson 006](../lessons/006-pico4-ultra-controller-profile-and-pose-fallback.md)
records a historical Ultra runtime with default/grip but no aim, requiring a
UI-pointer fallback. Neither configuration nor that old result establishes
current PICO 4 runtime semantics or worn registration.

The supplied earlier holodeploy audit used main
`0b8b9e5e6e73555a93fccbf4fb3ff434d4c96cc5`. The checkout read during this
registration had advanced to clean main
`c19d351182ba682a821b1db3c76dabd39a4d5872`; its
`contracts/operator_blueprint.md` still lacks "Pause ghost", and Degradation
explicitly says older-APK pruning is invisible to the host. Only that checkout
was inspected; other maintenance branches are outside this evidence.
No runtime, device, model-import, build, installation, or release result is
claimed by this registration.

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
