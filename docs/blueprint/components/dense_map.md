# `dense_map`

<!-- Generated from specs/blueprint/v1.json (sha256 5df3bac1ff21f022a03043fef26eb02975c20efd689c0eebd29044b1e61f89bb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Headset view of the host's dense map point cloud.

Map content arrives on the host's media_down result stream, never in
Blueprint state. `display` is `world` (1:1 at the host-supplied
map transform) or `minimap` (scaled by `scale`, `distance`
metres ahead of and `height_below_head` metres below the viewer).

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![dense_map: The host's point-cloud map, either life-size around you or as a tabletop minimap.](../illustrations/dense_map.svg)

*The host's point-cloud map, either life-size around you or as a tabletop minimap.*

### Python

```python
from operator_xr import BlueprintComponent

# Points arrive on the host's media_down stream, not in Blueprint state.
component = BlueprintComponent.dense_map(
    display="minimap",  # "world" = 1:1 around you, "minimap" = tabletop preview
    display_binding="map.display",
    properties={"scale": 0.2, "distance": 1.0, "height_below_head": 0.3},
)

state = {"map.display": "minimap"}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "dense_map",
        "type": "dense_map",
        "properties": {
            "scale": 0.2,
            "distance": 1.0,
            "height_below_head": 0.3,
            "display": "minimap"
        },
        "bindings": {"display": "map.display"}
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
        "map.display": "minimap"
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
        "id": "dense_map",
        "type": "dense_map",
        "properties": {
            "scale": 0.2,
            "distance": 1.0,
            "height_below_head": 0.3,
            "display": "minimap"
        },
        "bindings": {"display": "map.display"}
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "map.display": "minimap"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.dense_map(
    id='dense_map',
    *,
    display='world',
    display_binding=None,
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
    pub component_type: String,             // JSON "type": "dense_map"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// dense_map properties: visible, settings_label, display, scale, distance, height_below_head
// dense_map bindings:   visible, display
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "dense_map" (defaults shown):
{
  "id": "<unique id>",
  "type": "dense_map",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,           // boolean
    "settings_label": "",      // string
    "display": "world",        // string
    "scale": 0.2,              // number
    "distance": 1.0,           // number
    "height_below_head": 0.3   // number
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "display": "<state key>"   // optional, string
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| display | string | default "world" | one of world, minimap |
| scale | number | default 0.2 | 0.01 … 1 |
| distance | number | default 1.0 | 0.2 … 5 |
| height_below_head | number | default 0.3 | -1 … 2 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| display | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "dense_map",
  "type": "dense_map",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
