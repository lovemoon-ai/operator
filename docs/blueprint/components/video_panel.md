# `video_panel`

<!-- Generated from specs/blueprint/v1.json (sha256 5df3bac1ff21f022a03043fef26eb02975c20efd689c0eebd29044b1e61f89bb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Show the mode-owned first-person video view (singleton).

Blueprint controls the picture's visibility, `follow_camera` and
`distance` (metres); video transport is unaffected. Optional status
and system-performance bindings contain real host-supplied data.
Teleop keeps one read-only status display beside visible video, or
in content-sized compact cards below the main view when the picture is hidden,
minimized, waiting for its first frame, or has no video stream.
Compact cards keep the same text size, shrink unused width, and wrap
long messages. Hiding video does not stop status updates or reset recording.

System performance follows the headset's Show system performance
setting independently of picture visibility. Video receive/decode/
display FPS and latency remain separate diagnostics; they do not
represent host control-loop FPS. When a video retry preserves an old
picture but no new frames have been displayed for two seconds, video
diagnostics show no recent frames instead of cached latency.
Missing/empty host values show no
empty panel. Clear, disconnect and host replacement invalidate old
data; reconnect waits for current-session state. Without a host
status source, Teleop does not invent recording or performance data.
Status decorations and video controls render in the scene projection,
without consuming additional OpenXR composition layers when the panel
is restored.

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![video_panel: Content-sized read-only host status cards move below the main view when video is hidden or absent.](../illustrations/video_panel.svg)

*Content-sized read-only host status cards move below the main view when video is hidden or absent.*

### Python

```python
from operator_xr import BlueprintComponent

# Declare the status source even when the host sends no video.
# Enable Show system performance on the headset for host control-loop data.
component = BlueprintComponent.video_panel(
    follow_camera=True,
    visible_binding="video.visible",
    status_state_binding="rec.state",
    status_text_binding="rec.text",
    system_performance_text_binding="perf.text",
    properties={"distance": 2.5},
)

# Teleop displays these host values in compact read-only cards sized to their content.
# Short values leave no full-video-width background; long messages wrap.
# Changing video.visible only switches layout; it does not control recording.
state = {
    "video.visible": False,
    "rec.state": "recording",
    "rec.text": "REC 00:42",
    "perf.text": "Control loop 72 Hz · 18 ms",
}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "video_panel",
        "type": "video_panel",
        "properties": {"distance": 2.5, "follow_camera": true},
        "bindings": {
            "visible": "video.visible",
            "system_performance_text": "perf.text",
            "status_state": "rec.state",
            "status_text": "rec.text"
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
        "video.visible": false,
        "rec.state": "recording",
        "rec.text": "REC 00:42",
        "perf.text": "Control loop 72 Hz · 18 ms"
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
        "id": "video_panel",
        "type": "video_panel",
        "properties": {"distance": 2.5, "follow_camera": true},
        "bindings": {
            "visible": "video.visible",
            "system_performance_text": "perf.text",
            "status_state": "rec.state",
            "status_text": "rec.text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "video.visible": false,
      "rec.state": "recording",
      "rec.text": "REC 00:42",
      "perf.text": "Control loop 72 Hz · 18 ms"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.video_panel(
    id='video_panel',
    *,
    follow_camera=True,
    visible_binding=None,
    follow_camera_binding=None,
    system_performance_text_binding=None,
    status_state_binding=None,
    status_text_binding=None,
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
    pub component_type: String,             // JSON "type": "video_panel"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default true
}
// video_panel properties: visible, settings_label, follow_camera, distance
// video_panel bindings:   visible, follow_camera, system_performance_text, status_state, status_text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "video_panel" (defaults shown):
{
  "id": "<unique id>",
  "type": "video_panel",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,        // boolean
    "settings_label": "",   // string
    "follow_camera": true,  // boolean
    "distance": 3.0         // number
  },
  "bindings": {
    "visible": "<state key>",                  // optional, boolean
    "follow_camera": "<state key>",            // optional, boolean
    "system_performance_text": "<state key>",  // optional, string
    "status_state": "<state key>",             // optional, string
    "status_text": "<state key>"               // optional, string
  },
  "user_overridable": true
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| follow_camera | boolean | default true |  |
| distance | number | default 3.0 | 0.1 … 20.0 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| follow_camera | boolean | optional |  |
| system_performance_text | string | optional |  |
| status_state | string | optional |  |
| status_text | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "video_panel",
  "type": "video_panel",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
