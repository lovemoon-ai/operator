# `choice_dialog`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Automatically show up to three immediate-choice buttons in front of the wearer.

No choice is preselected and there is no dismiss action. The action
value is a JSON string with request_id, choice and a unique attempt.
The host validates identity and choice, then echoes the exact string
through acknowledged_request_binding on failure to enable retry, or
hides the dialog after committing. Buttons disable locally on press.
After ten seconds without acknowledgement they offer retry with a
timeout message. A changed request, hidden/suspended dialog or changed
availability cancels held pointer input. Older headsets omit this
unknown primitive.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | yes |
| Default anchor | head |
| Allowed anchors | head |
| Headset visibility override | no |

## Example

![choice_dialog: Automatically offers three immediate choices, waits for host acknowledgement, and allows retry on error.](../illustrations/choice_dialog.svg)

*Automatically offers three immediate choices, waits for host acknowledgement, and allows retry on error.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.choice_dialog(
    "result", action="episode.resolve",
    request_id_binding="result.id", visible_binding="result.visible",
    available_binding="result.available", text_binding="result.text",
    acknowledged_request_binding="result.ack", message_binding="result.message",
    choices=["success", "failure", "discarded"],
    button_labels=["Success + save", "Failure + save", "Discard + delete"],
    title="Recording stopped",
)
state = {"result.id": "episode-42", "result.visible": True, "result.available": True,
         "result.text": "Choose the result", "result.ack": "", "result.message": ""}
# A click emits a JSON string with request_id, choice and a unique attempt.
# Commit on the host, then publish result.visible=False.
# On error echo the exact event value to result.ack and explain in result.message.
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "result",
        "type": "choice_dialog",
        "properties": {
            "action": "episode.resolve",
            "title": "Recording stopped",
            "choices": ["success", "failure", "discarded"],
            "button_labels": ["Success + save", "Failure + save", "Discard + delete"]
        },
        "bindings": {
            "visible": "result.visible",
            "available": "result.available",
            "request_id": "result.id",
            "text": "result.text",
            "acknowledged_request": "result.ack",
            "message": "result.message"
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
        "result.id": "episode-42",
        "result.visible": true,
        "result.available": true,
        "result.text": "Choose the result",
        "result.ack": "",
        "result.message": ""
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
        "id": "result",
        "type": "choice_dialog",
        "properties": {
            "action": "episode.resolve",
            "title": "Recording stopped",
            "choices": ["success", "failure", "discarded"],
            "button_labels": ["Success + save", "Failure + save", "Discard + delete"]
        },
        "bindings": {
            "visible": "result.visible",
            "available": "result.available",
            "request_id": "result.id",
            "text": "result.text",
            "acknowledged_request": "result.ack",
            "message": "result.message"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "result.id": "episode-42",
      "result.visible": true,
      "result.available": true,
      "result.text": "Choose the result",
      "result.ack": "",
      "result.message": ""
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.choice_dialog(
    id,
    *,
    action,
    request_id_binding,
    visible_binding,
    available_binding,
    acknowledged_request_binding,
    message_binding,
    text_binding,
    choices,
    button_labels,
    title='Choose a result',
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
    pub component_type: String,             // JSON "type": "choice_dialog"
    pub anchor: String,                     // default "head": head
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default false
}
// choice_dialog properties: visible, settings_label, title, text, action, choices, button_labels, ack_timeout_s
// choice_dialog bindings:   visible, text, request_id, available, acknowledged_request, message
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "choice_dialog" (defaults shown):
{
  "id": "<unique id>",
  "type": "choice_dialog",
  "anchor": "head",  // head
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": false,            // boolean
    "settings_label": "",        // string
    "title": "Choose a result",  // string
    "text": "",                  // string
    "action": "<string>",        // required string
    "choices": [],               // string_array
    "button_labels": [],         // string_array
    "ack_timeout_s": 10.0        // number
  },
  "bindings": {
    "visible": "<state key>",               // optional, boolean
    "text": "<state key>",                  // optional, string
    "request_id": "<state key>",            // required, string
    "available": "<state key>",             // optional, boolean
    "acknowledged_request": "<state key>",  // optional, string
    "message": "<state key>"                // optional, string
  },
  "user_overridable": false
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default false |  |
| settings_label | string | default "" |  |
| title | string | default "Choose a result" |  |
| text | string | default "" |  |
| action | string | required |  |
| choices | string_array | default [] | length ≤ 3 |
| button_labels | string_array | default [] | length ≤ 3 |
| ack_timeout_s | number | default 10.0 | 1 … 30 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| text | string | optional |  |
| request_id | string | required |  |
| available | boolean | optional |  |
| acknowledged_request | string | optional |  |
| message | string | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | string |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "choice_dialog",
  "type": "choice_dialog",
  "anchor": "head",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"action": "example_action"},
  "bindings": {"request_id": "choice_dialog.request_id"},
  "user_overridable": false
}
```
