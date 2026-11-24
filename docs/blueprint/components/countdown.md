# `countdown`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Head-locked countdown before the host starts something (singleton).

Shows a large number (with a progress ring when `total_ms` is bound),
an explanation line (`text`, e.g. "Start recording") and an optional
`cancel_hint` (e.g. "Press again to cancel") in the centre of view,
above the system menu, on top of passthrough and video. It never
captures input. Not hideable from headset settings.

Clock: headset and host share no clock, so the host owns the deadline
on its own monotonic clock and, while `active` is true, publishes
`remaining_ms = max(0, deadline - now)` together with a new
`sample` token at 10 Hz or faster. The headset extrapolates from the
time it received each new sample (`remaining_ms - (now - receipt)`),
shows `ceil(ms / 1000)`, and smooths small corrections. Network delay
only makes the headset lag slightly behind. At 0 it holds until the
host publishes `active=false`; the headset never acts on reaching 0
and sends no events.

The countdown hides in the same frame when `active` is false (and no
outcome is pending), no new `sample` arrived for `stale_after_ms`
(100..5000, default 500), the bindings are missing or invalid, it is
hidden, the runtime is suspended (settings open, app paused or
unfocused), on disconnect, or on Blueprint replacement/clear.
Samples received while hidden or suspended are consumed without being
displayed. Resuming requires a new sample received after resumption;
cached samples never restart the countdown with a new receipt time.

Outcome: when a shown countdown ends with `active=false`, a
non-empty `outcome` (`started` green or `cancelled` amber) and a
new `sample` in the same snapshot, the headset shows
`outcome_text` (localized default when empty) for `outcome_ms`
(0..3000, default 1200; 0 disables it). A new `active=true`
replaces it immediately.

Peer gating: only headsets advertising `blueprint_hand_ops_v1`
receive this component; check `XrSession.stats().peer_capabilities`,
not local validation or `retain_supported`. The physical e-stop and
any safety logic remain host-owned.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | yes |
| Default anchor | head |
| Allowed anchors | head |
| Headset visibility override | no |
| Requires peer capability | blueprint_hand_ops_v1 |

## Example

![countdown: A head-locked countdown driven by host-published remaining time; it never triggers anything itself.](../illustrations/countdown.svg)

*A head-locked countdown driven by host-published remaining time; it never triggers anything itself.*

### Python

```python
from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises blueprint_hand_ops_v1.
component = BlueprintComponent.countdown(
    "rec.countdown", active_binding="cd.active", remaining_ms_binding="cd.remaining_ms",
    sample_binding="cd.sample", total_ms_binding="cd.total_ms", text_binding="cd.text",
    cancel_hint_binding="cd.hint", outcome_binding="cd.outcome",
    outcome_text_binding="cd.outcome_text",
)

# At >= 10 Hz while counting: remaining_ms = max(0, deadline - now) on the
# host clock, with a new sample token every time.
state = {"cd.active": True, "cd.remaining_ms": 1800, "cd.total_ms": 3000,
         "cd.sample": 17, "cd.text": "Start recording", "cd.hint": "Press again to cancel"}
# When done: {"cd.active": False, "cd.outcome": "started",
#             "cd.outcome_text": "Recording", "cd.sample": 18}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "rec.countdown",
        "type": "countdown",
        "bindings": {
            "active": "cd.active",
            "remaining_ms": "cd.remaining_ms",
            "sample": "cd.sample",
            "total_ms": "cd.total_ms",
            "text": "cd.text",
            "cancel_hint": "cd.hint",
            "outcome": "cd.outcome",
            "outcome_text": "cd.outcome_text"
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
        "cd.active": true,
        "cd.remaining_ms": 1800,
        "cd.total_ms": 3000,
        "cd.sample": 17,
        "cd.text": "Start recording",
        "cd.hint": "Press again to cancel"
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
        "id": "rec.countdown",
        "type": "countdown",
        "bindings": {
            "active": "cd.active",
            "remaining_ms": "cd.remaining_ms",
            "sample": "cd.sample",
            "total_ms": "cd.total_ms",
            "text": "cd.text",
            "cancel_hint": "cd.hint",
            "outcome": "cd.outcome",
            "outcome_text": "cd.outcome_text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "cd.active": true,
      "cd.remaining_ms": 1800,
      "cd.total_ms": 3000,
      "cd.sample": 17,
      "cd.text": "Start recording",
      "cd.hint": "Press again to cancel"
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.countdown(
    id='countdown',
    *,
    active_binding,
    remaining_ms_binding,
    sample_binding,
    total_ms_binding=None,
    text_binding=None,
    cancel_hint_binding=None,
    outcome_binding=None,
    outcome_text_binding=None,
    visible_binding=None,
    text='',
    cancel_hint='',
    stale_after_ms=500,
    outcome_ms=1200,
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
    pub component_type: String,             // JSON "type": "countdown"
    pub anchor: String,                     // default "head": head
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default false
}
// countdown properties: visible, settings_label, stale_after_ms, outcome_ms, text, cancel_hint
// countdown bindings:   visible, active, remaining_ms, total_ms, sample, text, cancel_hint, outcome, outcome_text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "countdown" (defaults shown):
{
  "id": "<unique id>",
  "type": "countdown",
  "anchor": "head",  // head
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,        // boolean
    "settings_label": "",   // string
    "stale_after_ms": 500,  // number
    "outcome_ms": 1200,     // number
    "text": "",             // string
    "cancel_hint": ""       // string
  },
  "bindings": {
    "visible": "<state key>",       // optional, boolean
    "active": "<state key>",        // required, boolean
    "remaining_ms": "<state key>",  // required, number
    "total_ms": "<state key>",      // optional, number
    "sample": "<state key>",        // required, integer
    "text": "<state key>",          // optional, string
    "cancel_hint": "<state key>",   // optional, string
    "outcome": "<state key>",       // optional, string
    "outcome_text": "<state key>"   // optional, string
  },
  "user_overridable": false
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| stale_after_ms | number | default 500 | 100 … 5000 |
| outcome_ms | number | default 1200 | 0 … 3000 |
| text | string | default "" |  |
| cancel_hint | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| active | boolean | required |  |
| remaining_ms | number | required | 0 … 60000 |
| total_ms | number | optional | 0 … 60000 |
| sample | integer | required | ≥ 0, semantics: refresh_token |
| text | string | optional |  |
| cancel_hint | string | optional |  |
| outcome | string | optional | one of , started, cancelled |
| outcome_text | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "countdown",
  "type": "countdown",
  "anchor": "head",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {"active": "countdown.active", "remaining_ms": "countdown.remaining_ms", "sample": "countdown.sample"},
  "user_overridable": false
}
```
