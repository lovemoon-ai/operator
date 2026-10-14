# `menu_item`

<!-- Generated from specs/blueprint/v1.json (sha256 5df3bac1ff21f022a03043fef26eb02975c20efd689c0eebd29044b1e61f89bb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Contribute one item to the system-owned hand/controller menu.

Optional item_key explicitly merges identical declarations in this
Blueprint. The first declaration owns the emitted event identity.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![menu_item: Adds a toggle row to the headset's own menu; clicking it sends an event to the host.](../illustrations/menu_item.svg)

*Adds a toggle row to the headset's own menu; clicking it sends an event to the host.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.menu_item(
    "gripper_toggle",
    title="Gripper",
    action="gripper.toggle",
    value_binding="gripper.enabled",
    available_binding="gripper.ready",
    locked_text="Enable",
    unlocked_text="Disable",
)

state = {"gripper.enabled": False, "gripper.ready": True}
# Clicking emits BlueprintEvent(action="gripper.toggle", value=True).
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "gripper_toggle",
        "type": "menu_item",
        "properties": {
            "title": "Gripper",
            "action": "gripper.toggle",
            "locked_text": "Enable",
            "unlocked_text": "Disable"
        },
        "bindings": {"value": "gripper.enabled", "available": "gripper.ready"}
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
        "gripper.enabled": false,
        "gripper.ready": true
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
        "id": "gripper_toggle",
        "type": "menu_item",
        "properties": {
            "title": "Gripper",
            "action": "gripper.toggle",
            "locked_text": "Enable",
            "unlocked_text": "Disable"
        },
        "bindings": {"value": "gripper.enabled", "available": "gripper.ready"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "gripper.enabled": false,
      "gripper.ready": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.menu_item(
    id,
    *,
    title,
    action,
    value_binding,
    available_binding=None,
    visible_binding=None,
    item_key='',
    locked_text='Enable',
    unlocked_text='Disable',
    unavailable_text='Unavailable',
    user_overridable=None,
    properties=None,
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
    pub component_type: String,             // JSON "type": "menu_item"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// menu_item properties: visible, settings_label, title, action, item_key, locked_text, unlocked_text, unavailable_text
// menu_item bindings:   visible, value, available
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "menu_item" (defaults shown):
{
  "id": "<unique id>",
  "type": "menu_item",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,                    // boolean
    "settings_label": "",               // string
    "title": "<string>",                // required string
    "action": "<string>",               // required string
    "item_key": "",                     // string
    "locked_text": "Enable",            // string
    "unlocked_text": "Disable",         // string
    "unavailable_text": "Unavailable"   // string
  },
  "bindings": {
    "visible": "<state key>",    // optional, boolean
    "value": "<state key>",      // required, boolean
    "available": "<state key>"   // optional, boolean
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
| item_key | string | default "" |  |
| locked_text | string | default "Enable" |  |
| unlocked_text | string | default "Disable" |  |
| unavailable_text | string | default "Unavailable" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | boolean | required |  |
| available | boolean | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | boolean |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "menu_item",
  "type": "menu_item",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "menu_item.value"},
  "user_overridable": true
}
```
