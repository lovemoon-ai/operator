# `marker`

<!-- Generated from specs/blueprint/v1.json (sha256 5df3bac1ff21f022a03043fef26eb02975c20efd689c0eebd29044b1e61f89bb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Goal or waypoint marker: `sphere`, `ring`, `arrow` or `pin`.

`size` is the marker extent in metres. The bound `position` is an
`[x, y, z]` offset in the component's local frame. An `arrow`
starts at that point and points along the component's local -Z.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world, head, left_controller, right_controller, left_palm, right_palm |
| Headset visibility override | yes |

## Example

![marker: A pin, sphere, ring or arrow marks a goal; its position can move with state.](../illustrations/marker.svg)

*A pin, sphere, ring or arrow marks a goal; its position can move with state.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.marker(
    "goal",
    shape="pin",  # sphere | ring | arrow | pin
    text="Goal A",
    position_binding="nav.goal",
    properties={"size": 0.3, "pulse": True},
)

state = {"nav.goal": [3.0, 0.0, -4.5]}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "goal",
        "type": "marker",
        "properties": {
            "size": 0.3,
            "pulse": true,
            "shape": "pin",
            "text": "Goal A"
        },
        "bindings": {"position": "nav.goal"}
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
        "nav.goal": [3.0, 0.0, -4.5]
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
        "id": "goal",
        "type": "marker",
        "properties": {
            "size": 0.3,
            "pulse": true,
            "shape": "pin",
            "text": "Goal A"
        },
        "bindings": {"position": "nav.goal"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "nav.goal": [3.0, 0.0, -4.5]
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.marker(
    id,
    *,
    shape='sphere',
    text='',
    anchor='world',
    transform=None,
    position_binding=None,
    color_binding=None,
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
    pub component_type: String,             // JSON "type": "marker"
    pub anchor: String,                     // default "world": world | head | left_controller | right_controller | left_palm | right_palm
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// marker properties: visible, settings_label, shape, color, size, text, pulse
// marker bindings:   visible, position, color, text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "marker" (defaults shown):
{
  "id": "<unique id>",
  "type": "marker",
  "anchor": "world",  // world | head | left_controller | right_controller | left_palm | right_palm
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": "",  // string
    "shape": "sphere",     // string
    "color": "#ffc233",    // color
    "size": 0.15,          // number
    "text": "",            // string
    "pulse": false         // boolean
  },
  "bindings": {
    "visible": "<state key>",   // optional, boolean
    "position": "<state key>",  // optional, number_array
    "color": "<state key>",     // optional, color
    "text": "<state key>"       // optional, string
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| shape | string | default "sphere" | one of sphere, ring, arrow, pin |
| color | color | default "#ffc233" |  |
| size | number | default 0.15 | 0.01 … 2 |
| text | string | default "" |  |
| pulse | boolean | default false |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| position | number_array | optional | length = 3 |
| color | color | optional |  |
| text | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "marker",
  "type": "marker",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
