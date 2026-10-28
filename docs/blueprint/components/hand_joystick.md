# `hand_joystick`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Visualize a host-computed virtual joystick around the operator's hand.

Render-only feedback for a fist-drag joystick: the host decides when
the fist is closed, the origin, dead zone, saturation and the
normalized output; the headset infers nothing from hand joints and
sends no events. One instance per hand; `side` is left/right.

Coordinates: `origin` `[x, y, z]` and `displacement` (raw hand
offset from the origin) are metres in the same space as
`XrFrame.hands` joint positions (Y up, headset play space) -- copy
them from `xr_state` without any axis conversion. `frame` is the
joystick orientation `[qx, qy, qz, qw]` in that space: local -Z is
forward, +X right, +Y up (typically the head yaw at fist close). The
component transform must stay identity, as for `hand_model`.
`axes` is `[right, forward]` in -1..1 after dead zone and
saturation.

`mode="planar"` draws a dead-zone disc and saturation ring in the
frame's horizontal plane, a ball at the hand and an arrow of
`axes * saturation_m` (e.g. walking). `mode="lateral"` draws a
+/-`saturation_m` bar along +X with a slider at `axes[0]` (e.g.
turning). `dead_zone_m` (0..0.1, default 0.02) and `saturation_m`
(0.02..0.3, default 0.1) are metres; bindings of the same name override
them. `text` (e.g. "0.42 m/s") floats 6 cm above the origin.

Publish a new `sample` with every update. The joystick hides in the
frame when `active` is false, no new `sample` arrived for
`stale_after_ms` (50..2000, default 300), data is invalid, the
XR origin/reference space changed (until a newer sample), the runtime
is suspended, or on disconnect.

Peer gating: only headsets advertising `blueprint_hand_ops_v1`
receive this component; check `XrSession.stats().peer_capabilities`.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |
| Requires peer capability | blueprint_hand_ops_v1 |

## Example

![hand_joystick: Draws the host's virtual joystick around the operator's fist: origin, dead zone, saturation ring and output.](../illustrations/hand_joystick.svg)

*Draws the host's virtual joystick around the operator's fist: origin, dead zone, saturation ring and output.*

### Python

```python
from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises blueprint_hand_ops_v1.
component = BlueprintComponent.hand_joystick(
    "walk", side="left", active_binding="walk.active", origin_binding="walk.origin",
    frame_binding="walk.frame", axes_binding="walk.axes", sample_binding="walk.sample",
    displacement_binding="walk.displacement", text_binding="walk.text",
)

# origin/displacement: metres in the XrFrame.hands space; frame: head yaw at
# fist close [qx, qy, qz, qw]; axes: [right, forward] in -1..1.
state = {"walk.active": True, "walk.origin": [0.12, 1.05, -0.32],
         "walk.frame": [0.0, 0.0, 0.0, 1.0], "walk.displacement": [0.02, 0.0, -0.05],
         "walk.axes": [0.0, 0.42], "walk.sample": 31, "walk.text": "0.42 m/s"}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "walk",
        "type": "hand_joystick",
        "properties": {"side": "left"},
        "bindings": {
            "active": "walk.active",
            "origin": "walk.origin",
            "frame": "walk.frame",
            "axes": "walk.axes",
            "sample": "walk.sample",
            "displacement": "walk.displacement",
            "text": "walk.text"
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
    publisher.update_values_json(r#"{
        "walk.active": true,
        "walk.origin": [0.12, 1.05, -0.32],
        "walk.frame": [0.0, 0.0, 0.0, 1.0],
        "walk.displacement": [0.02, 0.0, -0.05],
        "walk.axes": [0.0, 0.42],
        "walk.sample": 31,
        "walk.text": "0.42 m/s"
    }"#, now_ns)?;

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
        "id": "walk",
        "type": "hand_joystick",
        "properties": {"side": "left"},
        "bindings": {
            "active": "walk.active",
            "origin": "walk.origin",
            "frame": "walk.frame",
            "axes": "walk.axes",
            "sample": "walk.sample",
            "displacement": "walk.displacement",
            "text": "walk.text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "walk.active": true,
      "walk.origin": [0.12, 1.05, -0.32],
      "walk.frame": [0.0, 0.0, 0.0, 1.0],
      "walk.displacement": [0.02, 0.0, -0.05],
      "walk.axes": [0.0, 0.42],
      "walk.sample": 31,
      "walk.text": "0.42 m/s"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.hand_joystick(
    id,
    *,
    side,
    active_binding,
    origin_binding,
    frame_binding,
    axes_binding,
    sample_binding,
    displacement_binding=None,
    dead_zone_m_binding=None,
    saturation_m_binding=None,
    text_binding=None,
    visible_binding=None,
    mode='planar',
    dead_zone_m=0.02,
    saturation_m=0.1,
    stale_after_ms=300,
    color='#4fc3f7',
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
    pub component_type: String,             // JSON "type": "hand_joystick"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// hand_joystick properties: visible, settings_label, side, mode, dead_zone_m, saturation_m, stale_after_ms, color
// hand_joystick bindings:   visible, active, origin, frame, displacement, axes, dead_zone_m, saturation_m, text, sample
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "hand_joystick" (defaults shown):
{
  "id": "<unique id>",
  "type": "hand_joystick",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,        // boolean
    "settings_label": "",   // string
    "side": "<string>",     // required string
    "mode": "planar",       // string
    "dead_zone_m": 0.02,    // number
    "saturation_m": 0.1,    // number
    "stale_after_ms": 300,  // number
    "color": "#4fc3f7"      // color
  },
  "bindings": {
    "visible": "<state key>",       // optional, boolean
    "active": "<state key>",        // required, boolean
    "origin": "<state key>",        // required, number_array
    "frame": "<state key>",         // required, number_array
    "displacement": "<state key>",  // optional, number_array
    "axes": "<state key>",          // required, number_array
    "dead_zone_m": "<state key>",   // optional, number
    "saturation_m": "<state key>",  // optional, number
    "text": "<state key>",          // optional, string
    "sample": "<state key>"         // required, integer
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| side | string | required | one of left, right |
| mode | string | default "planar" | one of planar, lateral |
| dead_zone_m | number | default 0.02 | 0 … 0.1 |
| saturation_m | number | default 0.1 | 0.02 … 0.3 |
| stale_after_ms | number | default 300 | 50 … 2000 |
| color | color | default "#4fc3f7" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| active | boolean | required |  |
| origin | number_array | required | length = 3 |
| frame | number_array | required | length = 4 |
| displacement | number_array | optional | length = 3 |
| axes | number_array | required | length = 2 |
| dead_zone_m | number | optional | 0 … 0.1 |
| saturation_m | number | optional | 0.02 … 0.3 |
| text | string | optional |  |
| sample | integer | required | ≥ 0, semantics: refresh_token |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "hand_joystick",
  "type": "hand_joystick",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"side": "left"},
  "bindings": {"active": "hand_joystick.active", "origin": "hand_joystick.origin", "frame": "hand_joystick.frame", "axes": "hand_joystick.axes", "sample": "hand_joystick.sample"},
  "user_overridable": true
}
```
