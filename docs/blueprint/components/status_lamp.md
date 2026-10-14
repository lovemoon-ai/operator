# `status_lamp`

<!-- Generated from specs/blueprint/v1.json (sha256 5df3bac1ff21f022a03043fef26eb02975c20efd689c0eebd29044b1e61f89bb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Coloured status dot with an optional caption, e.g. on a controller.

The bound `state` string selects a colour: `active`, `warning`,
`error` and `inactive` have built-in colours, `colors` maps any
state to a custom colour, and states in `pulse_states` blink at
`pulse_hz`. `radius` is in metres.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world, head, left_controller, right_controller, left_palm, right_palm |
| Headset visibility override | yes |

## Example

![status_lamp: A coloured dot on the controller shows the robot's state; some states pulse.](../illustrations/status_lamp.svg)

*A coloured dot on the controller shows the robot's state; some states pulse.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.status_lamp(
    "robot_status",
    text="Robot",
    anchor="right_controller",
    state_binding="robot.status",
    text_binding="robot.status_text",
    properties={
        "colors": {"connecting": "#3b82f6"},  # custom state colour
        "pulse_states": ["connecting", "warning"],
    },
)

state = {"robot.status": "active", "robot.status_text": "Ready"}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "robot_status",
        "type": "status_lamp",
        "anchor": "right_controller",
        "properties": {
            "colors": {"connecting": "#3b82f6"},
            "pulse_states": ["connecting", "warning"],
            "text": "Robot"
        },
        "bindings": {"state": "robot.status", "text": "robot.status_text"}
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
        "robot.status": "active",
        "robot.status_text": "Ready"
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
        "id": "robot_status",
        "type": "status_lamp",
        "anchor": "right_controller",
        "properties": {
            "colors": {"connecting": "#3b82f6"},
            "pulse_states": ["connecting", "warning"],
            "text": "Robot"
        },
        "bindings": {"state": "robot.status", "text": "robot.status_text"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "robot.status": "active",
      "robot.status_text": "Ready"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.status_lamp(
    id,
    *,
    text='',
    anchor='world',
    transform=None,
    state_binding,
    text_binding=None,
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
    pub component_type: String,             // JSON "type": "status_lamp"
    pub anchor: String,                     // default "world": world | head | left_controller | right_controller | left_palm | right_palm
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// status_lamp properties: visible, settings_label, text, font_size, pixel_size, radius, colors, pulse_states, pulse_hz
// status_lamp bindings:   visible, state, text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "status_lamp" (defaults shown):
{
  "id": "<unique id>",
  "type": "status_lamp",
  "anchor": "world",  // world | head | left_controller | right_controller | left_palm | right_palm
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": "",  // string
    "text": "",            // string
    "font_size": 24,       // integer
    "pixel_size": 0.001,   // number
    "radius": 0.012,       // number
    "colors": {},          // color_map
    "pulse_states": [],    // string_array
    "pulse_hz": 2          // number
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "state": "<state key>",    // required, string
    "text": "<state key>"      // optional, string
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| text | string | default "" |  |
| font_size | integer | default 24 | 8 … 72 |
| pixel_size | number | default 0.001 | 0.0002 … 0.01 |
| radius | number | default 0.012 | 0.003 … 0.05 |
| colors | color_map | default {} |  |
| pulse_states | string_array | default [] |  |
| pulse_hz | number | default 2 | 0.5 … 8 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| state | string | required |  |
| text | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "status_lamp",
  "type": "status_lamp",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {"state": "status_lamp.state"},
  "user_overridable": true
}
```
