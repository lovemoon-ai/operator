# `text_input`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Contribute a free-text prompt row to the system-owned menu.

Selecting the row opens an in-headset editor with a virtual keyboard.
Submitting emits `action` with the entered text as a string value.
The headset drops empty submissions and caps input at `max_length`
characters; the host should still trim and validate the text, then
echo the accepted text through `value_binding` (the row shows it, or
`placeholder` while it is empty).

Gate on the connected peer's `blueprint_text_input_v1` Hello
capability (`XrSession.stats().peer_capabilities`). The bridge strips
text_input rows and their exclusive state keys per connection when that
capability is absent, so older headsets keep the rest of the Blueprint.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |
| Requires peer capability | blueprint_text_input_v1 |

## Example

![text_input: Adds a prompt row; the headset opens a keyboard editor and Send delivers the typed string to the host.](../illustrations/text_input.svg)

*Adds a prompt row; the headset opens a keyboard editor and Send delivers the typed string to the host.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.text_input(
    "prompt",
    title="Prompt",
    action="prompt.submit",
    value_binding="prompt.text",
    available_binding="prompt.ready",
    placeholder="Type a prompt",
    max_length=200,
)


def on_event(action: str, value: str) -> dict:
    """Send emits BlueprintEvent(action="prompt.submit", value=<typed text>)."""
    if action != "prompt.submit":
        return {}
    text = value.strip()[:200]  # the host owns trimming and validation
    return {"prompt.text": text} if text else {}


# Echo the accepted text back so the menu row shows it.
state = {"prompt.ready": True, **on_event("prompt.submit", "  walk forward two steps ")}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "prompt",
        "type": "text_input",
        "properties": {
            "title": "Prompt",
            "action": "prompt.submit",
            "placeholder": "Type a prompt",
            "max_length": 200
        },
        "bindings": {"value": "prompt.text", "available": "prompt.ready"}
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
        "prompt.ready": true,
        "prompt.text": "walk forward two steps"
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
        "id": "prompt",
        "type": "text_input",
        "properties": {
            "title": "Prompt",
            "action": "prompt.submit",
            "placeholder": "Type a prompt",
            "max_length": 200
        },
        "bindings": {"value": "prompt.text", "available": "prompt.ready"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "prompt.ready": true,
      "prompt.text": "walk forward two steps"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.text_input(
    id,
    *,
    title,
    action,
    value_binding,
    available_binding=None,
    visible_binding=None,
    item_key='',
    placeholder='',
    max_length=200,
    submit_text='Send',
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
    pub component_type: String,             // JSON "type": "text_input"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// text_input properties: visible, settings_label, title, action, item_key, placeholder, max_length, submit_text
// text_input bindings:   visible, value, available
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "text_input" (defaults shown):
{
  "id": "<unique id>",
  "type": "text_input",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,        // boolean
    "settings_label": "",   // string
    "title": "<string>",    // required string
    "action": "<string>",   // required string
    "item_key": "",         // string
    "placeholder": "",      // string
    "max_length": 200,      // integer
    "submit_text": "Send"   // string
  },
  "bindings": {
    "visible": "<state key>",    // optional, boolean
    "value": "<state key>",      // required, string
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
| placeholder | string | default "" |  |
| max_length | integer | default 200 | 1 … 4000 |
| submit_text | string | default "Send" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | string | required |  |
| available | boolean | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | string |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "text_input",
  "type": "text_input",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "text_input.value"},
  "user_overridable": true
}
```
