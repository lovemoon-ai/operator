# `controller_model`

<!-- Generated from specs/blueprint/v1.json (sha256 a5afe3f0466aa085a72772650f669e3e663f5b25463b2c43440d6ba0cee4eec5) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Offline translucent controller ghost at a historical xr_state pose.

World anchor only; same-side multiple instances are independent.
side is left/right. model IDs: auto, pico_4, pico_4_ultra, quest_2,
quest_3, quest_3s, quest_pro, generic. Explicit model wins; auto uses
nonempty bound profile first, then that side's runtime profile, then
generic. Bind the full OpenXR profile captured with the pause pose,
never a WebXR asset ID. Shared profiles cannot identify every hardware
generation; specify model when known. Explicit/runtime mismatches keep
the requested mesh and report approximate registration.

pose is exactly [x,y,z,qx,qy,qz,qw], metres and the same action/space
as xr_state.controllers[side].pose, not the UI ray. The APK applies
inverse(reported_runtime) * grip_runtime from valid same-tick poses.
No host grip conversion/offset is needed. A captured relation is frozen
per instance/profile/space/session. Without it the mesh is placed at
the reported pose and marked approximate, never following live hands.

Color defaults to white and multiplies texture RGB. Final alpha is
texture alpha * material alpha * color alpha * opacity.
opacity is 0..1 (default .4). No shadows, depth writes, collisions or
input interception; actual visual occlusion/alignment needs device QA.
smoothing_ms is 0..1000 (default 40): render-frame exponential position
interpolation and shortest-arc slerp. Zero and the first sample snap.

A valid static target persists without sample tokens or stale expiry,
including tracking loss. Bad arrays/nonfinite/zero quaternions do not
replace valid targets. Hiding/suspension preserves the instance target;
replacement/clear/disconnect destroys it. Space changes invalidate
targets until a new Blueprint revision/snapshot. Component transform
left-multiplies the bound world pose; identity reproduces xr_state
without applying XROrigin twice.

New SDK support does not imply old APK support. Use the dedicated
blueprint_pause_ghost_v1 capability or explicit lines/models mode
with a verified installed APK. Retain legacy lines for old APKs.
Render-only: matching, safety and resume remain host-owned.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![controller_model: Independent translucent controller snapshots.](../illustrations/controller_model.svg)

*Independent translucent controller snapshots.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.controller_model(
    "pause.left.controller", side="left", model="auto",
    pose_binding="pause.left.pose", profile_binding="pause.left.profile",
    color_binding="pause.color", visible_binding="pause.visible",
)
# Preserve these historical values while paused; no refresh token is needed.
state = {
    "pause.left.pose": [-0.25, 1.2, -0.4, 0, 0, 0, 1],
    "pause.left.profile": "/interaction_profiles/bytedance/pico4_controller",
    "pause.color": "#99ccff", "pause.visible": True,
}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "pause.left.controller",
        "type": "controller_model",
        "properties": {"side": "left", "model": "auto"},
        "bindings": {
            "pose": "pause.left.pose",
            "profile": "pause.left.profile",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(r##"{
        "pause.left.pose": [-0.25, 1.2, -0.4, 0, 0, 0, 1],
        "pause.left.profile": "/interaction_profiles/bytedance/pico4_controller",
        "pause.color": "#99ccff",
        "pause.visible": true
    }"##, now_ns)?;

    // Forward publisher.definition_message_json()? / state_message_json()? to the bridge.
    Ok(())
}
```

### C++

```cpp
#include <chrono>
#include <cstdint>

#include <operator/operator.hpp>

int main() {
  operator_sdk::BlueprintPublisher publisher;
  publisher.set_blueprint_json(R"({
    "schema": "operator.blueprint.v1",
    "blueprint_id": "demo",
    "revision": 1,
    "components": [{
        "id": "pause.left.controller",
        "type": "controller_model",
        "properties": {"side": "left", "model": "auto"},
        "bindings": {
            "pose": "pause.left.pose",
            "profile": "pause.left.profile",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "pause.left.pose": [-0.25, 1.2, -0.4, 0, 0, 0, 1],
      "pause.left.profile": "/interaction_profiles/bytedance/pico4_controller",
      "pause.color": "#99ccff",
      "pause.visible": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.controller_model(
    id,
    *,
    side,
    pose_binding,
    model='auto',
    opacity=0.4,
    smoothing_ms=40,
    profile_binding=None,
    color_binding=None,
    visible_binding=None,
    transform=None,
    properties=None,
    user_overridable=None,
)
```

### Rust

```rust
// operator_xr::BlueprintPublisher
pub fn set_blueprint_json(&self, blueprint: &str) -> Result<(), OperatorError>;
pub fn update_values_json(&self, values: &str, timestamp_ns: u64) -> Result<u64, OperatorError>;

// Each "components" entry deserializes into operator_xr::BlueprintComponent:
pub struct BlueprintComponent {
    pub id: String,
    pub component_type: String,             // JSON "type": "controller_model"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// controller_model properties: visible, settings_label, side, opacity, smoothing_ms, model
// controller_model bindings:   visible, pose, color, profile
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "controller_model" (defaults shown):
{
  "id": "<unique id>",
  "type": "controller_model",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": "",  // string
    "side": "<string>",    // required string
    "opacity": 0.4,        // number
    "smoothing_ms": 40,    // number
    "model": "auto"        // string
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "pose": "<state key>",     // required, number_array
    "color": "<state key>",    // optional, color
    "profile": "<state key>"   // optional, string
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| side | string | required |  |
| opacity | number | default 0.4 | 0 … 1 |
| smoothing_ms | number | default 40 | 0 … 1000 |
| model | string | default "auto" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| pose | number_array | required | length = 7 |
| color | color | optional |  |
| profile | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "controller_model",
  "type": "controller_model",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"side": "example_side"},
  "bindings": {"pose": "controller_model.pose"},
  "user_overridable": true
}
```
