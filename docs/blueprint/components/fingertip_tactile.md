# `fingertip_tactile`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Per-fingertip tactile feedback drawn on the operator's tracked hands.

Rest is a nearly invisible point (0.5 mm radius). Contact or shear
produces a solid-looking sphere (12–26 mm radius); proximity alone
does not enlarge it. Sphere size and opacity use the same contact
state, with separate normal and shear thresholds. A host may
explicitly map motor current to a dimensionless load estimate;
that is not measured contact force.

Each hand's bindings map `normal`, `tangential`, `direction`,
`proximity` (5 numbers) and `status` (5 integers) to state keys;
at least one complete hand is required. The optional `sample`
binding is a freshness token: tactile age refreshes only when it changes.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![fingertip_tactile: A tiny point at rest grows into a clearly visible sphere with touch or host-mapped motor load; proximity alone stays small.](../illustrations/fingertip_tactile.svg)

*A tiny point at rest grows into a clearly visible sphere with touch or host-mapped motor load; proximity alone stays small.*

### Python

```python
from operator_xr import BlueprintComponent

channels = ("normal", "tangential", "direction", "proximity", "status")
component = BlueprintComponent.fingertip_tactile(
    "touch",
    left_bindings={name: f"tactile.left.{name}" for name in channels},
    sample_binding="tactile.seq",
)

state = {  # thumb, index, middle, ring, little
    "tactile.left.normal": [65535, 4000, 100, 0, 0],
    "tactile.left.tangential": [1200, 200, 0, 0, 0],
    "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
    "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
    "tactile.left.status": [0, 0, 0, 0, 0],
    "tactile.seq": 5812,
}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "touch",
        "type": "fingertip_tactile",
        "bindings": {
            "left_normal": "tactile.left.normal",
            "left_tangential": "tactile.left.tangential",
            "left_direction": "tactile.left.direction",
            "left_proximity": "tactile.left.proximity",
            "left_status": "tactile.left.status",
            "sample": "tactile.seq"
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
        "tactile.left.normal": [65535, 4000, 100, 0, 0],
        "tactile.left.tangential": [1200, 200, 0, 0, 0],
        "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
        "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
        "tactile.left.status": [0, 0, 0, 0, 0],
        "tactile.seq": 5812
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
        "id": "touch",
        "type": "fingertip_tactile",
        "bindings": {
            "left_normal": "tactile.left.normal",
            "left_tangential": "tactile.left.tangential",
            "left_direction": "tactile.left.direction",
            "left_proximity": "tactile.left.proximity",
            "left_status": "tactile.left.status",
            "sample": "tactile.seq"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "tactile.left.normal": [65535, 4000, 100, 0, 0],
      "tactile.left.tangential": [1200, 200, 0, 0, 0],
      "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
      "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
      "tactile.left.status": [0, 0, 0, 0, 0],
      "tactile.seq": 5812
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.fingertip_tactile(
    id,
    *,
    left_bindings=None,
    right_bindings=None,
    sample_binding=None,
    visible_binding=None,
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
    pub component_type: String,             // JSON "type": "fingertip_tactile"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// fingertip_tactile properties: visible, settings_label
// fingertip_tactile bindings:   visible, left_normal, left_tangential, left_direction, left_proximity, left_status, right_normal, right_tangential, right_direction, right_proximity, right_status, sample
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "fingertip_tactile" (defaults shown):
{
  "id": "<unique id>",
  "type": "fingertip_tactile",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": ""   // string
  },
  "bindings": {
    "visible": "<state key>",           // optional, boolean
    "left_normal": "<state key>",       // optional, number_array
    "left_tangential": "<state key>",   // optional, number_array
    "left_direction": "<state key>",    // optional, number_array
    "left_proximity": "<state key>",    // optional, number_array
    "left_status": "<state key>",       // optional, integer_array
    "right_normal": "<state key>",      // optional, number_array
    "right_tangential": "<state key>",  // optional, number_array
    "right_direction": "<state key>",   // optional, number_array
    "right_proximity": "<state key>",   // optional, number_array
    "right_status": "<state key>",      // optional, integer_array
    "sample": "<state key>"             // optional, integer
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| left_normal | number_array | optional | length = 5; group left_hand |
| left_tangential | number_array | optional | length = 5; group left_hand |
| left_direction | number_array | optional | length = 5; group left_hand |
| left_proximity | number_array | optional | length = 5; group left_hand |
| left_status | integer_array | optional | length = 5; group left_hand |
| right_normal | number_array | optional | length = 5; group right_hand |
| right_tangential | number_array | optional | length = 5; group right_hand |
| right_direction | number_array | optional | length = 5; group right_hand |
| right_proximity | number_array | optional | length = 5; group right_hand |
| right_status | integer_array | optional | length = 5; group right_hand |
| sample | integer | optional | ≥ 0, semantics: refresh_token |

- Binding group `left_hand`: left_normal, left_tangential, left_direction, left_proximity, left_status — bind all or none.
- Binding group `right_hand`: right_normal, right_tangential, right_direction, right_proximity, right_status — bind all or none.
- At least one complete binding group is required.

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "fingertip_tactile",
  "type": "fingertip_tactile",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {"left_normal": "fingertip_tactile.left_normal", "left_tangential": "fingertip_tactile.left_tangential", "left_direction": "fingertip_tactile.left_direction", "left_proximity": "fingertip_tactile.left_proximity", "left_status": "fingertip_tactile.left_status"},
  "user_overridable": true
}
```
