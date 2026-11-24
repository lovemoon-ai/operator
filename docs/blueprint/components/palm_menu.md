# `palm_menu`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Compatibility declaration; contributes one row to the system menu.

Equivalent to `menu_item`: the legacy palm anchor no longer positions
a panel. Selecting the row emits `action` with the toggled value.
The optional `text` / `title` / `detail` bindings, `order` and
`ack_*` bindings behave as on `menu_item`.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | left_palm |
| Allowed anchors | left_palm, right_palm |
| Headset visibility override | yes |

## Example

![palm_menu: Legacy form: open your palm and tap the row with the other hand's index finger.](../illustrations/palm_menu.svg)

*Legacy form: open your palm and tap the row with the other hand's index finger.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.palm_menu(
    "teleop_lock",
    title="Teleop",
    action="teleop.lock",
    value_binding="teleop.unlocked",
    anchor="left_palm",
)

state = {"teleop.unlocked": False}
# Touching "Unlock" emits BlueprintEvent(action="teleop.lock", value=True).
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "teleop_lock",
        "type": "palm_menu",
        "anchor": "left_palm",
        "properties": {"title": "Teleop", "action": "teleop.lock"},
        "bindings": {"value": "teleop.unlocked"}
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
        "teleop.unlocked": false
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
        "id": "teleop_lock",
        "type": "palm_menu",
        "anchor": "left_palm",
        "properties": {"title": "Teleop", "action": "teleop.lock"},
        "bindings": {"value": "teleop.unlocked"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "teleop.unlocked": false
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.palm_menu(
    id,
    *,
    title,
    action,
    value_binding,
    anchor='left_palm',
    available_binding=None,
    visible_binding=None,
    locked_text='Unlock',
    unlocked_text='Lock',
    unavailable_text='Unavailable',
    properties=None,
    user_overridable=None,
    text_binding=None,
    title_binding=None,
    detail_binding=None,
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
    pub component_type: String,             // JSON "type": "palm_menu"
    pub anchor: String,                     // default "left_palm": left_palm | right_palm
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// palm_menu properties: visible, settings_label, title, action, item_key, locked_text, unlocked_text, unavailable_text, order
// palm_menu bindings:   visible, value, available, text, title, detail, ack_sequence, ack_result, ack_text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "palm_menu" (defaults shown):
{
  "id": "<unique id>",
  "type": "palm_menu",
  "anchor": "left_palm",  // left_palm | right_palm
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,                    // boolean
    "settings_label": "",               // string
    "title": "<string>",                // required string
    "action": "<string>",               // required string
    "item_key": "",                     // string
    "locked_text": "Unlock",            // string
    "unlocked_text": "Lock",            // string
    "unavailable_text": "Unavailable",  // string
    "order": 0                          // integer
  },
  "bindings": {
    "visible": "<state key>",       // optional, boolean
    "value": "<state key>",         // required, boolean
    "available": "<state key>",     // optional, boolean
    "text": "<state key>",          // optional, string
    "title": "<state key>",         // optional, string
    "detail": "<state key>",        // optional, string
    "ack_sequence": "<state key>",  // optional, integer
    "ack_result": "<state key>",    // optional, string
    "ack_text": "<state key>"       // optional, string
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
| locked_text | string | default "Unlock" |  |
| unlocked_text | string | default "Lock" |  |
| unavailable_text | string | default "Unavailable" |  |
| order | integer | default 0 | -100 … 100 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | boolean | required |  |
| available | boolean | optional |  |
| text | string | optional |  |
| title | string | optional |  |
| detail | string | optional |  |
| ack_sequence | integer | optional | ≥ 0 |
| ack_result | string | optional | one of , accepted, rejected, deferred |
| ack_text | string | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | boolean |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "palm_menu",
  "type": "palm_menu",
  "anchor": "left_palm",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "palm_menu.value"},
  "user_overridable": true
}
```
