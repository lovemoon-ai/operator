# `label`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Billboard text attached to the world, head, a controller or a palm.

`text` is the static fallback; a bound `text` or `color` state
value replaces it at runtime. `pixel_size` is metres per font pixel.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world, head, left_controller, right_controller, left_palm, right_palm |
| Headset visibility override | yes |

## Example

![label: Outlined text that can float in the world or follow your head, a controller or a palm.](../illustrations/label.svg)

*Outlined text that can float in the world or follow your head, a controller or a palm.*

### Python

```python
from operator_xr import BlueprintComponent, BlueprintTransform

component = BlueprintComponent.label(
    "battery",
    anchor="world",
    transform=BlueprintTransform(position=(0.0, 1.6, -2.0)),
    text_binding="robot.battery_text",
    properties={"font_size": 40, "color": "#ffffff"},
)

state = {"robot.battery_text": "Battery 87%"}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "battery",
        "type": "label",
        "anchor": "world",
        "transform": {"position": [0.0, 1.6, -2.0]},
        "properties": {"font_size": 40, "color": "#ffffff"},
        "bindings": {"text": "robot.battery_text"}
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
        "robot.battery_text": "Battery 87%"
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
        "id": "battery",
        "type": "label",
        "anchor": "world",
        "transform": {"position": [0.0, 1.6, -2.0]},
        "properties": {"font_size": 40, "color": "#ffffff"},
        "bindings": {"text": "robot.battery_text"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "robot.battery_text": "Battery 87%"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.label(
    id,
    *,
    text='',
    anchor='world',
    transform=None,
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
    pub component_type: String,             // JSON "type": "label"
    pub anchor: String,                     // default "world": world | head | left_controller | right_controller | left_palm | right_palm
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// label properties: visible, settings_label, text, font_size, pixel_size, outline_size, no_depth_test, color
// label bindings:   visible, text, color
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "label" (defaults shown):
{
  "id": "<unique id>",
  "type": "label",
  "anchor": "world",  // world | head | left_controller | right_controller | left_palm | right_palm
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,        // boolean
    "settings_label": "",   // string
    "text": "",             // string
    "font_size": 32,        // integer
    "pixel_size": 0.0015,   // number
    "outline_size": 6,      // integer
    "no_depth_test": true,  // boolean
    "color": "#ffffff"      // color
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "text": "<state key>",     // optional, string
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
| text | string | default "" |  |
| font_size | integer | default 32 | 8 … 96 |
| pixel_size | number | default 0.0015 | 0.0002 … 0.01 |
| outline_size | integer | default 6 | 0 … 24 |
| no_depth_test | boolean | default true |  |
| color | color | default "#ffffff" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| text | string | optional |  |
| color | color | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "label",
  "type": "label",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
