# `input_binding`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Both physical triggers held continuously -> action with a request ID.

Echo the string event.value in acknowledged_request_binding and publish
success atomically. Only a matching successful acknowledgement causes
confirmation haptics. The headset owns timing and input arbitration.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | no |

## Example

![input_binding: Hold both triggers for a confirmed action; the controllers buzz when the host acknowledges it.](../illustrations/input_binding.svg)

*Hold both triggers for a confirmed action; the controllers buzz when the host acknowledges it.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.input_binding(
    "reset_hold",
    action="robot.reset",
    available_binding="reset.available",
    required_binding="reset.required",
    acknowledged_request_binding="reset.ack",
    success_binding="reset.ok",
    target_component="robot",
    hold_seconds=1.0,
)

# After handling the event, echo its request ID with the result:
state = {"reset.available": True, "reset.required": False,
         "reset.ack": "req-7f3a", "reset.ok": True}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "reset_hold",
        "type": "input_binding",
        "properties": {
            "action": "robot.reset",
            "hold_seconds": 1.0,
            "target_component": "robot"
        },
        "bindings": {
            "available": "reset.available",
            "required": "reset.required",
            "acknowledged_request": "reset.ack",
            "success": "reset.ok"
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
    publisher.update_values_json(&json!({
        "reset.available": true,
        "reset.required": false,
        "reset.ack": "req-7f3a",
        "reset.ok": true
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
        "id": "reset_hold",
        "type": "input_binding",
        "properties": {
            "action": "robot.reset",
            "hold_seconds": 1.0,
            "target_component": "robot"
        },
        "bindings": {
            "available": "reset.available",
            "required": "reset.required",
            "acknowledged_request": "reset.ack",
            "success": "reset.ok"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "reset.available": true,
      "reset.required": false,
      "reset.ack": "req-7f3a",
      "reset.ok": true
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.input_binding(
    id,
    *,
    action,
    available_binding,
    required_binding,
    acknowledged_request_binding,
    success_binding,
    message_binding=None,
    target_component='',
    hold_seconds=1.0,
    ack_timeout_seconds=3.0,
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
    pub component_type: String,             // JSON "type": "input_binding"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default false
}
// input_binding properties: visible, settings_label, gesture, action, hold_seconds, ack_timeout_seconds, target_component
// input_binding bindings:   visible, available, required, acknowledged_request, success, message
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "input_binding" (defaults shown):
{
  "id": "<unique id>",
  "type": "input_binding",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,                 // boolean
    "settings_label": "",            // string
    "gesture": "dual_trigger_hold",  // string
    "action": "<string>",            // required string
    "hold_seconds": 1,               // number
    "ack_timeout_seconds": 3,        // number
    "target_component": ""           // string
  },
  "bindings": {
    "visible": "<state key>",               // optional, boolean
    "available": "<state key>",             // required, boolean
    "required": "<state key>",              // required, boolean
    "acknowledged_request": "<state key>",  // required, string
    "success": "<state key>",               // required, boolean
    "message": "<state key>"                // optional, string
  },
  "user_overridable": false
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| gesture | string | default "dual_trigger_hold" |  |
| action | string | required |  |
| hold_seconds | number | default 1 | 0.5 … 5 |
| ack_timeout_seconds | number | default 3 | 0.5 … 10 |
| target_component | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| available | boolean | required |  |
| required | boolean | required |  |
| acknowledged_request | string | required |  |
| success | boolean | required |  |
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
  "id": "input_binding",
  "type": "input_binding",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"action": "example_action"},
  "bindings": {"available": "input_binding.available", "required": "input_binding.required", "acknowledged_request": "input_binding.acknowledged_request", "success": "input_binding.success"},
  "user_overridable": false
}
```
