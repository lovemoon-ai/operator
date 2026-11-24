# `menu_action`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Momentary button row in the system-owned hand/controller menu.

Use it for actions without an on/off value: STOP, start/stop
recording, mark success/failure, switch mode. The row appears in both
the bare-hand palm menu (right index finger poke) and the controller
menu (Menu button + right ray). `text` / `detail` are the static
main and second-line texts; bound `text` / `detail` replace them.
`available` (default true) greys the row out and blocks presses;
`unavailable_text` then replaces the main text when non-empty.
`highlight` draws an emphasized (breathing outline) state, e.g.
"recording". Not hideable from headset settings.

`style` is `normal`, `primary` (blue) or `danger` (red). The
first visible `danger` row is pinned full-width at the top of the
robot section at a fixed position, so a STOP button never moves; other
rows are sorted by `(order, declaration order)` (`order`
-100..100) in a two-column grid. Keep to one danger row and at most
six other rows to avoid paging.

Each press emits one `BlueprintEvent` with `action` and `value` =
the `intent` string the headset was showing at press time (`""`
when unbound). A controller trigger pins that row's intent and value
when pressed; releasing it never adopts a host update received while
it was held. A changed intent is rejected locally. The host must check
the event against its current state and
reject a stale intent instead of performing the opposite action
(e.g. bind `intent="enter_teleop"` while the text reads "Stand ->
Teleop"). A STOP handler may ignore the intent and always stop. The
headset keeps no value, never repeats a press during one contact, and
sends nothing while the row is unavailable, hidden, just re-laid-out,
suspended or after a reconnect. `event.timestamp_ns` is headset
`godot_ticks_ns`, the same clock domain as `XrFrame.timestamp_ns`,
so recordings can be trimmed at the exact press.

Acknowledgement (all `system_menu` rows): bind `ack_sequence`
(integer), `ack_result` (`accepted`, `rejected`, `deferred` or
`""`) and optionally `ack_text`. A row shows feedback only when
`ack_sequence` equals the `BlueprintEvent.sequence` that row last
emitted, so many rows may share one set of keys; the recommended keys
are `ui.ack.sequence`, `ui.ack.result` and `ui.ack.text`.
Publish the acknowledgement in the same `blueprint.update` snapshot
that applies the resulting state change. `deferred` means the action
was taken over by a longer flow such as a `countdown`. A row with
`ack_sequence` bound shows "no response" if no matching
acknowledgement arrives within about 2 s; disconnect, Blueprint
replacement and suspension clear pending acknowledgements.

Peer gating: only headsets advertising `blueprint_hand_ops_v1`
receive this component; the bridge strips it (and state keys only it
uses) for older headsets. Check
`BLUEPRINT_HAND_OPS_CAPABILITY in XrSession.stats().peer_capabilities`
before relying on it. `Blueprint` validation and the Rust
`Blueprint::retain_supported` only reflect this SDK's local spec and
say nothing about the connected headset. Never rely on a bare-hand STOP
button on an old APK; keep the physical e-stop and controller paths.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | no |
| Requires peer capability | blueprint_hand_ops_v1 |

## Example

![menu_action: Momentary button rows (STOP, recording, labels) with intent-checked events and per-row acknowledgement.](../illustrations/menu_action.svg)

*Momentary button rows (STOP, recording, labels) with intent-checked events and per-row acknowledgement.*

### Python

```python
from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises blueprint_hand_ops_v1
# (check session.stats().peer_capabilities); old APKs never receive it.
component = BlueprintComponent.menu_action(
    "rec.toggle", action="rec.toggle", text="Start recording", style="primary",
    order=10, text_binding="rec.text", intent_binding="rec.intent",
    highlight_binding="rec.active", ack_sequence_binding="ui.ack.sequence",
    ack_result_binding="ui.ack.result", ack_text_binding="ui.ack.text",
)

state = {"rec.text": "Start recording", "rec.intent": "start", "rec.active": False}
# A press emits BlueprintEvent(action="rec.toggle", value="start"). Check the
# intent against your state, then acknowledge in the same update that applies it:
# {"ui.ack.sequence": event.sequence, "ui.ack.result": "deferred",
#  "ui.ack.text": "Countdown"}
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "rec.toggle",
        "type": "menu_action",
        "properties": {
            "action": "rec.toggle",
            "text": "Start recording",
            "style": "primary",
            "order": 10
        },
        "bindings": {
            "text": "rec.text",
            "highlight": "rec.active",
            "intent": "rec.intent",
            "ack_sequence": "ui.ack.sequence",
            "ack_result": "ui.ack.result",
            "ack_text": "ui.ack.text"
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
        "rec.text": "Start recording",
        "rec.intent": "start",
        "rec.active": false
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
        "id": "rec.toggle",
        "type": "menu_action",
        "properties": {
            "action": "rec.toggle",
            "text": "Start recording",
            "style": "primary",
            "order": 10
        },
        "bindings": {
            "text": "rec.text",
            "highlight": "rec.active",
            "intent": "rec.intent",
            "ack_sequence": "ui.ack.sequence",
            "ack_result": "ui.ack.result",
            "ack_text": "ui.ack.text"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "rec.text": "Start recording",
      "rec.intent": "start",
      "rec.active": false
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.menu_action(
    id,
    *,
    action,
    text='',
    detail='',
    unavailable_text='',
    style='normal',
    order=0,
    item_key='',
    text_binding=None,
    detail_binding=None,
    available_binding=None,
    visible_binding=None,
    highlight_binding=None,
    intent_binding=None,
    ack_sequence_binding=None,
    ack_result_binding=None,
    ack_text_binding=None,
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
    pub component_type: String,             // JSON "type": "menu_action"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default false
}
// menu_action properties: visible, settings_label, action, text, detail, unavailable_text, style, order, item_key
// menu_action bindings:   visible, text, detail, available, highlight, intent, ack_sequence, ack_result, ack_text
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "menu_action" (defaults shown):
{
  "id": "<unique id>",
  "type": "menu_action",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,         // boolean
    "settings_label": "",    // string
    "action": "<string>",    // required string
    "text": "",              // string
    "detail": "",            // string
    "unavailable_text": "",  // string
    "style": "normal",       // string
    "order": 0,              // integer
    "item_key": ""           // string
  },
  "bindings": {
    "visible": "<state key>",       // optional, boolean
    "text": "<state key>",          // optional, string
    "detail": "<state key>",        // optional, string
    "available": "<state key>",     // optional, boolean
    "highlight": "<state key>",     // optional, boolean
    "intent": "<state key>",        // optional, string
    "ack_sequence": "<state key>",  // optional, integer
    "ack_result": "<state key>",    // optional, string
    "ack_text": "<state key>"       // optional, string
  },
  "user_overridable": false
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| action | string | required |  |
| text | string | default "" |  |
| detail | string | default "" |  |
| unavailable_text | string | default "" |  |
| style | string | default "normal" | one of normal, primary, danger |
| order | integer | default 0 | -100 … 100 |
| item_key | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| text | string | optional |  |
| detail | string | optional |  |
| available | boolean | optional |  |
| highlight | boolean | optional |  |
| intent | string | optional |  |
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
  "id": "menu_action",
  "type": "menu_action",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"action": "example_action"},
  "bindings": {},
  "user_overridable": false
}
```
