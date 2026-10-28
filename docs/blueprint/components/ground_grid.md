# `ground_grid`

<!-- Generated from specs/blueprint/v1.json (sha256 a5afe3f0466aa085a72772650f669e3e663f5b25463b2c43440d6ba0cee4eec5) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Transparent XZ floor grid; dimensions/spacing/line width are metres.

`placement_target` shares a robot component's local recenter offset,
not its animated base pose. Set the grid's transform to the desired
ground origin; it stays stationary as the robot walks or jumps.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![ground_grid: A metre-scaled floor grid that stays put while the robot walks.](../illustrations/ground_grid.svg)

*A metre-scaled floor grid that stays put while the robot walks.*

### Python

```python
from operator_xr import BlueprintComponent, BlueprintTransform

component = BlueprintComponent.ground_grid(
    "floor",
    placement_target="robot",  # moves with the robot's recenter
    transform=BlueprintTransform(position=(0.0, 0.0, 0.0)),
    properties={"size": 6.0, "spacing": 0.5, "major_every": 4},
)

state = {}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "floor",
        "type": "ground_grid",
        "properties": {
            "size": 6.0,
            "spacing": 0.5,
            "major_every": 4,
            "placement_target": "robot"
        }
    });

    let publisher = BlueprintPublisher::new();
    publisher.set_blueprint_json(&json!({
        "schema": "operator.blueprint.v1",
        "blueprint_id": "demo",
        "revision": 1,
        "components": [component]
    }).to_string())?;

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
        "id": "floor",
        "type": "ground_grid",
        "properties": {
            "size": 6.0,
            "spacing": 0.5,
            "major_every": 4,
            "placement_target": "robot"
        }
    }]
  })");

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.ground_grid(
    id='ground',
    *,
    placement_target='',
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
    pub component_type: String,             // JSON "type": "ground_grid"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// ground_grid properties: visible, settings_label, size, spacing, major_every, line_width, color, major_color, placement_target
// ground_grid bindings:   visible
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "ground_grid" (defaults shown):
{
  "id": "<unique id>",
  "type": "ground_grid",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,             // boolean
    "settings_label": "",        // string
    "size": 8,                   // number
    "spacing": 0.5,              // number
    "major_every": 5,            // integer
    "line_width": 0.01,          // number
    "color": "#8094aa66",        // color
    "major_color": "#b7cee099",  // color
    "placement_target": ""       // string
  },
  "bindings": {
    "visible": "<state key>"   // optional, boolean
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| size | number | default 8 | 1 … 40 |
| spacing | number | default 0.5 | 0.1 … 5 |
| major_every | integer | default 5 | 2 … 10 |
| line_width | number | default 0.01 | 0.001 … 0.05 |
| color | color | default "#8094aa66" |  |
| major_color | color | default "#b7cee099" |  |
| placement_target | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "ground_grid",
  "type": "ground_grid",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
