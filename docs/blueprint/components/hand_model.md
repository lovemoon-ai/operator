# `hand_model`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Offline skinned hand ghost driven only by this instance's history.

World anchor only; left/right and same-side instances are independent.
joints is exactly 182 numbers: 26 spatial poses [x,y,z,qx,qy,qz,qw],
in xr_state.hands tracking space, metres. OpenXR order: palm=0,
wrist=1; thumb metacarpal/proximal/distal/tip=2..5; index metacarpal/
proximal/intermediate/distal/tip=6..10; middle=11..15; ring=16..20;
little=21..25. These are spatial poses, never parent-local rotations.
The APK converts to skeleton parent-local poses with imported inverse
binds and handedness mapping. It never modifies the live tracker or
uses a live XRHandModifier3D to drive historical instances.

No validity mask: capture only all 26 valid positions AND orientations.
Never zero-pad lost joints. Keep the historical snapshot through
subsequent live tracking loss. Until a complete snapshot exists,
publish visible=false and omit joints.

Color defaults to white and multiplies texture RGB; final alpha is
texture alpha * material alpha * color alpha * opacity.
opacity is 0..1, default .4. No shadows, depth writes, collisions or
input interception. smoothing_ms is 0..1000, default 40: render-frame
exponential position interpolation/shortest-arc slerp; zero and the
first sample snap. Static targets have no sample/stale expiry.
Bad lengths/nonfinite/zero quaternions retain valid targets.

Component transform left-multiplies each spatial joint pose; the APK
maps tracking space to scene world once, with identity preserving the
xr_state.hands space. Space/origin changes invalidate targets until a
new Blueprint revision/snapshot. Hiding/suspension preserves targets;
replacement/clear/disconnect destroys them.
Use blueprint_pause_ghost_v1 or verified explicit models/lines mode,
not local retain_supported, to select legacy lines on old APKs.
Matching, safety and resume remain host-owned.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![hand_model: Skinned historical hands; each instance retains its own pose.](../illustrations/hand_model.svg)

*Skinned historical hands; each instance retains its own pose.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.hand_model(
    "pause.left.hand", side="left", joints_binding="pause.left.joints",
    color_binding="pause.color", visible_binding="pause.visible",
)
# An illustrative spatial snapshot, NOT live tracker data or a device test.
# Production: capture all 26 valid positions AND orientations in OpenXR order.
positions = [(-0.25, 1.2, -0.4), (-0.25, 1.16, -0.4)]
positions += [(-0.29, 1.19 + 0.015 * i, -0.4) for i in range(4)]
for finger in range(4):
    positions += [(-0.28 + 0.02 * finger, 1.2 + 0.02 * i, -0.4) for i in range(5)]
state = {
    "pause.left.joints": [value for p in positions for value in (*p, 0, 0, 0, 1)],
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
        "id": "pause.left.hand",
        "type": "hand_model",
        "properties": {"side": "left"},
        "bindings": {
            "joints": "pause.left.joints",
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
        "pause.left.joints": [-0.25, 1.2, -0.4, 0, 0, 0, 1, -0.25, 1.16, -0.4, 0, 0, 0, 1, -0.29, 1.19, -0.4, 0, 0, 0, 1, -0.29, 1.2049999999999998, -0.4, 0, 0, 0, 1, -0.29, 1.22, -0.4, 0, 0, 0, 1, -0.29, 1.2349999999999999, -0.4, 0, 0, 0, 1, -0.28, 1.2, -0.4, 0, 0, 0, 1, -0.28, 1.22, -0.4, 0, 0, 0, 1, -0.28, 1.24, -0.4, 0, 0, 0, 1, -0.28, 1.26, -0.4, 0, 0, 0, 1, -0.28, 1.28, -0.4, 0, 0, 0, 1, -0.26, 1.2, -0.4, 0, 0, 0, 1, -0.26, 1.22, -0.4, 0, 0, 0, 1, -0.26, 1.24, -0.4, 0, 0, 0, 1, -0.26, 1.26, -0.4, 0, 0, 0, 1, -0.26, 1.28, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.2, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.22, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.24, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.26, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.28, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.2, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.22, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.24, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.26, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.28, -0.4, 0, 0, 0, 1],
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
        "id": "pause.left.hand",
        "type": "hand_model",
        "properties": {"side": "left"},
        "bindings": {
            "joints": "pause.left.joints",
            "color": "pause.color",
            "visible": "pause.visible"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "pause.left.joints": [-0.25, 1.2, -0.4, 0, 0, 0, 1, -0.25, 1.16, -0.4, 0, 0, 0, 1, -0.29, 1.19, -0.4, 0, 0, 0, 1, -0.29, 1.2049999999999998, -0.4, 0, 0, 0, 1, -0.29, 1.22, -0.4, 0, 0, 0, 1, -0.29, 1.2349999999999999, -0.4, 0, 0, 0, 1, -0.28, 1.2, -0.4, 0, 0, 0, 1, -0.28, 1.22, -0.4, 0, 0, 0, 1, -0.28, 1.24, -0.4, 0, 0, 0, 1, -0.28, 1.26, -0.4, 0, 0, 0, 1, -0.28, 1.28, -0.4, 0, 0, 0, 1, -0.26, 1.2, -0.4, 0, 0, 0, 1, -0.26, 1.22, -0.4, 0, 0, 0, 1, -0.26, 1.24, -0.4, 0, 0, 0, 1, -0.26, 1.26, -0.4, 0, 0, 0, 1, -0.26, 1.28, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.2, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.22, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.24, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.26, -0.4, 0, 0, 0, 1, -0.24000000000000002, 1.28, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.2, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.22, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.24, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.26, -0.4, 0, 0, 0, 1, -0.22000000000000003, 1.28, -0.4, 0, 0, 0, 1],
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
BlueprintComponent.hand_model(
    id,
    *,
    side,
    joints_binding,
    opacity=0.4,
    smoothing_ms=40,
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
    pub component_type: String,             // JSON "type": "hand_model"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// hand_model properties: visible, settings_label, side, opacity, smoothing_ms
// hand_model bindings:   visible, joints, color
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "hand_model" (defaults shown):
{
  "id": "<unique id>",
  "type": "hand_model",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": "",  // string
    "side": "<string>",    // required string
    "opacity": 0.4,        // number
    "smoothing_ms": 40     // number
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "joints": "<state key>",   // required, number_array
    "color": "<state key>"     // optional, color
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

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| joints | number_array | required | length = 182 |
| color | color | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "hand_model",
  "type": "hand_model",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"side": "example_side"},
  "bindings": {"joints": "hand_model.joints"},
  "user_overridable": true
}
```
