# `robot_model`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Display a robot-hosted GLB; angles are radians in `joint_names` order.

Assets are fetched from the connected robot at `asset_port` using
`/blueprint-assets/<asset_sha256>.glb`. No APK robot bundle is used.

`base_pose` is [x, y, z, qx, qy, qz, qw] in the component's local
XR frame (metres, Y up). Publish all three bindings together; change
`sample` only for a new robot sample, not for unrelated UI updates.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![robot_model: The headset downloads the robot mesh once, then animates it from joint state.](../illustrations/robot_model.svg)

*The headset downloads the robot mesh once, then animates it from joint state.*

### Python

```python
from operator_xr import BlueprintComponent

# Usually: asset = mujoco_asset.from_mujoco(model, root_body=..., joint_names=...)
#          component = asset.component("robot", asset_port=8765, ...)
component = BlueprintComponent.robot_model(
    "robot",
    asset_sha256="9f2c4e7a1b3d5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8",
    asset_size=1_482_112,
    asset_port=8765,  # served by RobotAssetServer on the robot host
    joint_names=["hip", "knee", "ankle"],
    joint_positions_binding="robot.q",
    base_pose_binding="robot.base",
    sample_binding="robot.sample",
)

state = {
    "robot.q": [0.35, -0.70, 0.35],  # radians, joint_names order
    "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],  # x y z qx qy qz qw
    "robot.sample": 1024,  # bump once per new robot sample
}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "robot",
        "type": "robot_model",
        "properties": {
            "asset_sha256": "9f2c4e7a1b3d5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8",
            "asset_size": 1482112,
            "asset_port": 8765,
            "joint_names": ["hip", "knee", "ankle"]
        },
        "bindings": {
            "joint_positions": "robot.q",
            "base_pose": "robot.base",
            "sample": "robot.sample"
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
        "robot.q": [0.35, -0.7, 0.35],
        "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],
        "robot.sample": 1024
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
        "id": "robot",
        "type": "robot_model",
        "properties": {
            "asset_sha256": "9f2c4e7a1b3d5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8",
            "asset_size": 1482112,
            "asset_port": 8765,
            "joint_names": ["hip", "knee", "ankle"]
        },
        "bindings": {
            "joint_positions": "robot.q",
            "base_pose": "robot.base",
            "sample": "robot.sample"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "robot.q": [0.35, -0.7, 0.35],
      "robot.base": [0.0, 0.8, -2.0, 0.0, 0.0, 0.0, 1.0],
      "robot.sample": 1024
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.robot_model(
    id,
    *,
    asset_sha256,
    asset_size,
    asset_port,
    joint_names,
    joint_positions_binding,
    base_pose_binding,
    sample_binding,
    visible_binding=None,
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
    pub component_type: String,             // JSON "type": "robot_model"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// robot_model properties: visible, settings_label, asset_sha256, asset_size, asset_port, joint_names, smoothing_ms, stale_after_ms
// robot_model bindings:   visible, joint_positions, base_pose, sample
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "robot_model" (defaults shown):
{
  "id": "<unique id>",
  "type": "robot_model",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,                  // boolean
    "settings_label": "",             // string
    "asset_sha256": "<string>",       // required string
    "asset_size": "<integer>",        // required integer
    "asset_port": "<integer>",        // required integer
    "joint_names": "<string_array>",  // required string_array
    "smoothing_ms": 40,               // number
    "stale_after_ms": 500             // number
  },
  "bindings": {
    "visible": "<state key>",          // optional, boolean
    "joint_positions": "<state key>",  // required, number_array
    "base_pose": "<state key>",        // required, number_array
    "sample": "<state key>"            // required, integer
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| asset_sha256 | string | required |  |
| asset_size | integer | required | 20 … 67108864 |
| asset_port | integer | required | 1 … 65535 |
| joint_names | string_array | required |  |
| smoothing_ms | number | default 40 | 0 … 1000 |
| stale_after_ms | number | default 500 | 50 … 10000 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| joint_positions | number_array | required |  |
| base_pose | number_array | required | length = 7 |
| sample | integer | required | ≥ 0, semantics: refresh_token |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "robot_model",
  "type": "robot_model",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"asset_sha256": "example_asset_sha256", "asset_size": 20, "asset_port": 1, "joint_names": []},
  "bindings": {"joint_positions": "robot_model.joint_positions", "base_pose": "robot_model.base_pose", "sample": "robot_model.sample"},
  "user_overridable": true
}
```
