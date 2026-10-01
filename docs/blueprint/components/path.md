# `path`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Polyline such as a planned route drawn on the ground.

`points` and the bound `points` state value are flat
`[x0, y0, z0, x1, y1, z1, ...]` lists of at most 2048 points in the
component's local XR frame (metres, Y up). `width` is in metres.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![path: A route drawn as a tube on the floor, updated from a list of points.](../illustrations/path.svg)

*A route drawn as a tube on the floor, updated from a list of points.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.path(
    "route",
    points_binding="nav.route",
    properties={"width": 0.08, "color": "#33ccff"},
)

# Flat [x0, y0, z0, x1, y1, z1, ...] in metres, Y up.
state = {"nav.route": [0.0, 0.02, 0.0,  0.8, 0.02, -1.5,  2.4, 0.02, -2.6,  3.0, 0.02, -4.5]}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "route",
        "type": "path",
        "properties": {"width": 0.08, "color": "#33ccff"},
        "bindings": {"points": "nav.route"}
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

    let now_ns = SystemTime::now().duration_since(UNIX_EPOCH)?.as_nanos() as u64;
    publisher.update_values_json(&json!({
        "nav.route": [0.0, 0.02, 0.0, 0.8, 0.02, -1.5, 2.4, 0.02, -2.6, 3.0, 0.02, -4.5]
    }).to_string(), now_ns)?;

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
        "id": "route",
        "type": "path",
        "properties": {"width": 0.08, "color": "#33ccff"},
        "bindings": {"points": "nav.route"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "nav.route": [0.0, 0.02, 0.0, 0.8, 0.02, -1.5, 2.4, 0.02, -2.6, 3.0, 0.02, -4.5]
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.path(
    id,
    *,
    points=(),
    points_binding=None,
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
    pub component_type: String,             // JSON "type": "path"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// path properties: visible, settings_label, points, color, width, closed, no_depth_test
// path bindings:   visible, points, color
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "path" (defaults shown):
{
  "id": "<unique id>",
  "type": "path",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,         // boolean
    "settings_label": "",    // string
    "points": [],            // number_array
    "color": "#33ccff",      // color
    "width": 0.05,           // number
    "closed": false,         // boolean
    "no_depth_test": false   // boolean
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "points": "<state key>",   // optional, number_array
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
| points | number_array | default [] | length ≤ 6144 |
| color | color | default "#33ccff" |  |
| width | number | default 0.05 | 0.005 … 0.5 |
| closed | boolean | default false |  |
| no_depth_test | boolean | default false |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| points | number_array | optional | length ≤ 6144 |
| color | color | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "path",
  "type": "path",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
