# `menu_select`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Contribute a choose-one row to the system-owned hand/controller menu.

The row shows `title` and the bound `value` (`empty_text` when it
is `""`). Clicking it opens a dialog in front of the wearer listing
the bound `options` (a string array), with the current value
preselected, titled `dialog_title` (`title` when empty). Confirm
emits `action` with the chosen option string, even when it equals
the current value; Cancel, disconnect, a Blueprint replacement or
`available` turning false closes the dialog without an event. The
headset never changes `value` itself: publish the accepted choice.
Empty strings in `options` are selectable and emit `""`. If a
state update changes the options or selected choice during a pointer
press, that press is cancelled; press again to confirm the new choice.

Optional: bound `title` replaces the static title, `detail` adds a
small second line, `order` (-100..100) sorts robot rows, and the
`ack_*` bindings acknowledge the confirmed choice's event sequence
(rule described on `menu_action`).

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![menu_select: Adds a row that opens a choose-one dialog; Confirm sends the chosen option to the host.](../illustrations/menu_select.svg)

*Adds a row that opens a choose-one dialog; Confirm sends the chosen option to the host.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.menu_select(
    "task",
    title="Task",
    action="task.select",
    options_binding="task.options",
    value_binding="task.current",
    available_binding="task.ready",
    dialog_title="Choose a task",
)

state = {"task.options": ["Pick cup", "Open drawer", "Wipe table"],
         "task.current": "", "task.ready": True}
# Choosing "Open drawer" and pressing Confirm emits
# BlueprintEvent(action="task.select", value="Open drawer").
# Publish {"task.current": "Open drawer"} once the host accepts it.
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "task",
        "type": "menu_select",
        "properties": {
            "title": "Task",
            "action": "task.select",
            "dialog_title": "Choose a task"
        },
        "bindings": {
            "options": "task.options",
            "value": "task.current",
            "available": "task.ready"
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
        "task.options": ["Pick cup", "Open drawer", "Wipe table"],
        "task.current": "",
        "task.ready": true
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
        "id": "task",
        "type": "menu_select",
        "properties": {
            "title": "Task",
            "action": "task.select",
            "dialog_title": "Choose a task"
        },
        "bindings": {
            "options": "task.options",
            "value": "task.current",
            "available": "task.ready"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "task.options": ["Pick cup", "Open drawer", "Wipe table"],
      "task.current": "",
      "task.ready": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.menu_select(
    id,
    *,
    title,
    action,
    options_binding,
    value_binding,
    available_binding=None,
    visible_binding=None,
    item_key='',
    dialog_title='',
    confirm_text='Confirm',
    cancel_text='Cancel',
    empty_text='Not set',
    unavailable_text='Unavailable',
    user_overridable=None,
    properties=None,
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
    pub component_type: String,             // JSON "type": "menu_select"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// menu_select properties: visible, settings_label, title, action, item_key, dialog_title, confirm_text, cancel_text, empty_text, unavailable_text, order
// menu_select bindings:   visible, options, value, available, title, detail, ack_sequence, ack_result, ack_text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "menu_select" (defaults shown):
{
  "id": "<unique id>",
  "type": "menu_select",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,                    // boolean
    "settings_label": "",               // string
    "title": "<string>",                // required string
    "action": "<string>",               // required string
    "item_key": "",                     // string
    "dialog_title": "",                 // string
    "confirm_text": "Confirm",          // string
    "cancel_text": "Cancel",            // string
    "empty_text": "Not set",            // string
    "unavailable_text": "Unavailable",  // string
    "order": 0                          // integer
  },
  "bindings": {
    "visible": "<state key>",       // optional, boolean
    "options": "<state key>",       // required, string_array
    "value": "<state key>",         // required, string
    "available": "<state key>",     // optional, boolean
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
| dialog_title | string | default "" |  |
| confirm_text | string | default "Confirm" |  |
| cancel_text | string | default "Cancel" |  |
| empty_text | string | default "Not set" |  |
| unavailable_text | string | default "Unavailable" |  |
| order | integer | default 0 | -100 … 100 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| options | string_array | required |  |
| value | string | required |  |
| available | boolean | optional |  |
| title | string | optional |  |
| detail | string | optional |  |
| ack_sequence | integer | optional | ≥ 0 |
| ack_result | string | optional | one of , accepted, rejected, deferred |
| ack_text | string | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | string |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "menu_select",
  "type": "menu_select",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"options": "menu_select.options", "value": "menu_select.value"},
  "user_overridable": true
}
```
