# `model_lighting`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

One shadow-free key/fill rig per Blueprint, lighting robot_model only.

Configure key/fill energy and colors in properties. The transform's
rotation rotates both light directions; position has no effect.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![model_lighting: A warm key light and a cool fill light, used only for robot models.](../illustrations/model_lighting.svg)

*A warm key light and a cool fill light, used only for robot models.*

### Python

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.model_lighting(
    "lighting",
    key_energy_binding="light.key",
    properties={
        "key_energy": 1.6, "key_color": "#fff4e8",  # warm key light
        "fill_energy": 0.6, "fill_color": "#d7e7ff",  # cool fill light
    },
)

state = {"light.key": 2.0}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "lighting",
        "type": "model_lighting",
        "properties": {
            "key_energy": 1.6,
            "key_color": "#fff4e8",
            "fill_energy": 0.6,
            "fill_color": "#d7e7ff"
        },
        "bindings": {"key_energy": "light.key"}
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
        "light.key": 2.0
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
        "id": "lighting",
        "type": "model_lighting",
        "properties": {
            "key_energy": 1.6,
            "key_color": "#fff4e8",
            "fill_energy": 0.6,
            "fill_color": "#d7e7ff"
        },
        "bindings": {"key_energy": "light.key"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "light.key": 2.0
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.model_lighting(
    id='lighting',
    *,
    visible_binding=None,
    key_energy_binding=None,
    fill_energy_binding=None,
    transform=None,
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
    pub component_type: String,             // JSON "type": "model_lighting"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// model_lighting properties: visible, settings_label, key_energy, fill_energy, key_color, fill_color
// model_lighting bindings:   visible, key_energy, fill_energy
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "model_lighting" (defaults shown):
{
  "id": "<unique id>",
  "type": "model_lighting",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,          // boolean
    "settings_label": "",     // string
    "key_energy": 1.6,        // number
    "fill_energy": 0.6,       // number
    "key_color": "#fff4e8",   // color
    "fill_color": "#d7e7ff"   // color
  },
  "bindings": {
    "visible": "<state key>",      // optional, boolean
    "key_energy": "<state key>",   // optional, number
    "fill_energy": "<state key>"   // optional, number
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| key_energy | number | default 1.6 | 0 … 4 |
| fill_energy | number | default 0.6 | 0 … 2 |
| key_color | color | default "#fff4e8" |  |
| fill_color | color | default "#d7e7ff" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| key_energy | number | optional | 0 … 4 |
| fill_energy | number | optional | 0 … 2 |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "model_lighting",
  "type": "model_lighting",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
