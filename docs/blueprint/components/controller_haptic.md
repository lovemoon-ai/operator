# `controller_haptic`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Trigger physical controller feedback from host state, without geometry.

World Node3D, multiple instances; side is left/right. pulse is a required
refresh_token binding: integral JSON number in [-9007199254740991,
9007199254740991] (2**53-1, exactly representable through JSON/Godot).
Booleans, fractions, nonfinite and out-of-range values are rejected.
The first valid value only establishes a baseline. Each observed change
emits once, including decreases; equal values and skipped numbers never
replay. Send a baseline state before changing the token.

amplitude defaults to .5 (0..1); duration_ms to 50 (10..1000); enabled
to true. Optional bindings override these properties using the same
accepted snapshot as pulse. Parameter-only changes never vibrate.
Invalid snapshots are rejected atomically without changing the baseline.
An omitted pulse does not reset it. Disabled, hidden, suspended,
untracked, unbound or hand-tracking samples consume tokens silently;
enabling/tracking recovery never replays them.

Pulses call Haptics.pulse with milliseconds converted to seconds and
delay zero. A new same-side pulse replaces the current OpenXR output;
no timers, event queue or catch-up. Components run in Blueprint array
order, so the last eligible changed instance on a side wins that state.
Left and right are independent. Local UI haptics keep their behavior.

Every accepted Blueprint, including an identical ID/revision resend,
rebuilds instances and baselines: its first valid state is silent.
Clear/removal/recreation/disconnect/host or connection generation change
also rebuilds; no old tokens are replayed. No periodic effects survive.
A currently submitted hardware pulse may finish within duration_ms.

Gate on the real connected peer's blueprint_controller_haptic_v1 Hello
capability (XrSession.stats().peer_capabilities), never retain_supported
or spec hash. The bridge strips components whose primitive declares a
`peer_capability` the connected headset did not advertise, together
with their exclusive state keys, preserving shared keys and other
components. Unknown components are ignored by consumers;
keep other Blueprint components and legacy pause-ghost lines active.
Robot matching, resume, deadman and safety remain host-owned.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | no |
| Requires peer capability | blueprint_controller_haptic_v1 |

## Example

![controller_haptic: Only a changed token pulses the tracked physical controller.](../illustrations/controller_haptic.svg)

*Only a changed token pulses the tracked physical controller.*

### Python

```python
from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises
# blueprint_controller_haptic_v1; see python/examples/controller_haptic.py.
component = BlueprintComponent.controller_haptic(
    "align.left.haptic", side="left", pulse_binding="align.left.pulse",
    amplitude_binding="align.amplitude", duration_ms_binding="align.duration_ms",
    enabled_binding="align.enabled",
)
# Initial value is silent. Update parameters AND token together to vibrate once.
state = {"align.left.pulse": 0, "align.amplitude": 0.6,
         "align.duration_ms": 60, "align.enabled": True}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "align.left.haptic",
        "type": "controller_haptic",
        "properties": {"side": "left"},
        "bindings": {
            "pulse": "align.left.pulse",
            "amplitude": "align.amplitude",
            "duration_ms": "align.duration_ms",
            "enabled": "align.enabled"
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
        "align.left.pulse": 0,
        "align.amplitude": 0.6,
        "align.duration_ms": 60,
        "align.enabled": true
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
        "id": "align.left.haptic",
        "type": "controller_haptic",
        "properties": {"side": "left"},
        "bindings": {
            "pulse": "align.left.pulse",
            "amplitude": "align.amplitude",
            "duration_ms": "align.duration_ms",
            "enabled": "align.enabled"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "align.left.pulse": 0,
      "align.amplitude": 0.6,
      "align.duration_ms": 60,
      "align.enabled": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.controller_haptic(
    id,
    *,
    side,
    pulse_binding,
    amplitude=0.5,
    duration_ms=50,
    enabled=True,
    amplitude_binding=None,
    duration_ms_binding=None,
    enabled_binding=None,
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
    pub component_type: String,             // JSON "type": "controller_haptic"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default false
}
// controller_haptic properties: visible, settings_label, side, amplitude, duration_ms, enabled
// controller_haptic bindings:   visible, pulse, amplitude, duration_ms, enabled
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "controller_haptic" (defaults shown):
{
  "id": "<unique id>",
  "type": "controller_haptic",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": "",  // string
    "side": "<string>",    // required string
    "amplitude": 0.5,      // number
    "duration_ms": 50,     // number
    "enabled": true        // boolean
  },
  "bindings": {
    "visible": "<state key>",      // optional, boolean
    "pulse": "<state key>",        // required, integer
    "amplitude": "<state key>",    // optional, number
    "duration_ms": "<state key>",  // optional, number
    "enabled": "<state key>"       // optional, boolean
  },
  "user_overridable": false
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| side | string | required | one of left, right |
| amplitude | number | default 0.5 | 0 … 1 |
| duration_ms | number | default 50 | 10 … 1000 |
| enabled | boolean | default true |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| pulse | integer | required | -9007199254740991 … 9007199254740991, semantics: refresh_token |
| amplitude | number | optional | 0 … 1 |
| duration_ms | number | optional | 10 … 1000 |
| enabled | boolean | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "controller_haptic",
  "type": "controller_haptic",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"side": "left"},
  "bindings": {"pulse": "controller_haptic.pulse"},
  "user_overridable": false
}
```
