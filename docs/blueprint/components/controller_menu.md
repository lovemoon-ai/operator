# `controller_menu`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Compatibility declaration; contributes rows to the system menu.

`detail` keeps its original meaning: the detail text shown at the
bottom of the menu. The optional `text` / `title` bindings,
`order` and `ack_*` bindings behave as on `menu_item`.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | yes |
| Default anchor | left_controller |
| Allowed anchors | left_controller |
| Headset visibility override | yes |

## Example

![controller_menu: Legacy form: adds a main row and an optional secondary row to the system menu.](../illustrations/controller_menu.svg)

*Legacy form: adds a main row and an optional secondary row to the system menu.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.controller_menu(
    "arm_menu",
    title="Arm power",
    action="arm.power",
    value_binding="arm.powered",
    detail_binding="arm.detail",
    secondary_action="arm.reset",
    secondary_text="Reset",
)

state = {"arm.powered": True, "arm.detail": "Joint 3 warm (61 °C)"}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "arm_menu",
        "type": "controller_menu",
        "properties": {
            "title": "Arm power",
            "action": "arm.power",
            "secondary_action": "arm.reset",
            "secondary_text": "Reset"
        },
        "bindings": {"value": "arm.powered", "detail": "arm.detail"}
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
        "arm.powered": true,
        "arm.detail": "Joint 3 warm (61 °C)"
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
        "id": "arm_menu",
        "type": "controller_menu",
        "properties": {
            "title": "Arm power",
            "action": "arm.power",
            "secondary_action": "arm.reset",
            "secondary_text": "Reset"
        },
        "bindings": {"value": "arm.powered", "detail": "arm.detail"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"json({
      "arm.powered": true,
      "arm.detail": "Joint 3 warm (61 °C)"
  })json", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.controller_menu(
    id,
    *,
    title,
    action,
    value_binding,
    available_binding=None,
    visible_binding=None,
    locked_text='Unlock',
    unlocked_text='Lock',
    unavailable_text='Unavailable',
    secondary_action='',
    secondary_text='',
    secondary_available_binding=None,
    detail_binding=None,
    properties=None,
    user_overridable=None,
    text_binding=None,
    title_binding=None,
    order=None,
    ack_sequence_binding=None,
    ack_result_binding=None,
    ack_text_binding=None,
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
    pub component_type: String,             // JSON "type": "controller_menu"
    pub anchor: String,                     // default "left_controller": left_controller
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// controller_menu properties: visible, settings_label, title, action, locked_text, unlocked_text, unavailable_text, secondary_action, secondary_text, item_key, secondary_item_key, order
// controller_menu bindings:   visible, value, available, secondary_available, detail, text, title, ack_sequence, ack_result, ack_text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "controller_menu" (defaults shown):
{
  "id": "<unique id>",
  "type": "controller_menu",
  "anchor": "left_controller",  // left_controller
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,                    // boolean
    "settings_label": "",               // string
    "title": "<string>",                // required string
    "action": "<string>",               // required string
    "locked_text": "Unlock",            // string
    "unlocked_text": "Lock",            // string
    "unavailable_text": "Unavailable",  // string
    "secondary_action": "",             // string
    "secondary_text": "",               // string
    "item_key": "",                     // string
    "secondary_item_key": "",           // string
    "order": 0                          // integer
  },
  "bindings": {
    "visible": "<state key>",              // optional, boolean
    "value": "<state key>",                // required, boolean
    "available": "<state key>",            // optional, boolean
    "secondary_available": "<state key>",  // optional, boolean
    "detail": "<state key>",               // optional, string
    "text": "<state key>",                 // optional, string
    "title": "<state key>",                // optional, string
    "ack_sequence": "<state key>",         // optional, integer
    "ack_result": "<state key>",           // optional, string
    "ack_text": "<state key>"              // optional, string
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| title | string | required |  |
| action | string | required |  |
| locked_text | string | default "Unlock" |  |
| unlocked_text | string | default "Lock" |  |
| unavailable_text | string | default "Unavailable" |  |
| secondary_action | string | default "" |  |
| secondary_text | string | default "" |  |
| item_key | string | default "" |  |
| secondary_item_key | string | default "" |  |
| order | integer | default 0 | -100 … 100 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | boolean | required |  |
| available | boolean | optional |  |
| secondary_available | boolean | optional |  |
| detail | string | optional |  |
| text | string | optional |  |
| title | string | optional |  |
| ack_sequence | integer | optional | ≥ 0 |
| ack_result | string | optional | one of , accepted, rejected, deferred |
| ack_text | string | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | boolean |
| secondary_action | secondary_action | boolean |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "controller_menu",
  "type": "controller_menu",
  "anchor": "left_controller",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "controller_menu.value"},
  "user_overridable": true
}
```
