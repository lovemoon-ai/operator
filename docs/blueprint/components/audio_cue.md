# `audio_cue`

<!-- Generated from specs/blueprint/v1.json (sha256 b006ecb76aeb7525dd17f7805569e9ba57420790216de58d094fd866227a7dc8) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Play a host-selected short melody, independent of physical controllers.

Require the CURRENT connected peer's blueprint_audio_cue_v1 Hello in
stats.peer_capabilities; re-evaluate each generation/connection_generation.
Local schema knowledge, retain_supported and spec hashes are not gates.
The bridge strips unsupported audio_cue and its exclusive state keys,
preserving shared keys, haptics, ghosts and other Blueprint components.

pulse and notes are required binding declarations. In a state snapshot
supply both or neither. pulse is an integral JSON number in
[-9007199254740991, 9007199254740991]; bool/fraction/nonfinite are invalid.
notes is an array of 0..4 strings from do/re/mi/fa/low, in playback order.
[] with a changed pulse cancels. Missing both preserves the baseline
without triggering; a single missing member or null rejects the entire
snapshot. enabled defaults true; volume defaults 1 (finite 0..1).
Optional bindings fall back to properties when absent; bad types/ranges
reject atomically without consuming tokens. SDK update() merges values:
send notes AND pulse in one update to replace a batch atomically.

First valid pulse is a silent baseline. Same token and parameter-only
changes never replay; jumps/decreases execute only the observed batch.
Latest-wins transport may lose whole batches: no network exactly-once
promise. Valid disabled/muted/hidden/suspended samples consume then drop;
recovery never replays. enabled=false, volume=0 or lifecycle invalidation
stops current audio even with the same token. Local Display settings'
Mute host audio cues persists and cannot be overridden by the host.

One global non-overlapping channel per runtime, at most four notes.
Last eligible changed instance in Blueprint array order replaces the
channel, including an empty batch; no backlog. Disabled instances cancel
only their own active batch. One synthesized PCM buffer has 80 ms notes,
20 ms gaps: four notes = 380 ms (do 523.25, re 587.33, mi 659.25,
fa 698.46, low 261.63 Hz), 5 ms fades and -12 dB peak before volume.
Planned batch onset is local snapshot acceptance (t_accept); if the
start check now-t_accept is >40 ms before/after synthesis, drop the batch.
Exactly 40 ms is eligible. Once started at t_start, note i has PCM onset
t_start+i*100 ms, i=0..3. At each process callback, mixer lateness is
(now-t_start)-floor(playback_position_seconds*1000); >40 ms drops all
remaining audio, exactly 40 ms alone does not. There is no per-note timer,
compression of gaps or catch-up. Playback also stops when elapsed is
greater than PCM duration+40 ms, at the next observable process callback.
Cancel/replace stops the old player first; replacement overwrites its
stream and t_start/deadline. No callback or queued old sequence can
restart it or stop the replacement at an old deadline.
These are local software scheduling checks, not measured speaker/DAC
latency or hard deadlines during a blocked callback. Already mixed device
output cannot be recalled; no host clock age inference is made.

Every accepted Blueprint, even identical ID/revision, clear/removal/
recreation/disconnect/host/session/connection generation resets current
audio and silent baselines. Background/pause/focus loss cancels promptly.
Sound requires a focused OpenXR session and valid tracked head, but no
physical controller. Head tracking loss/recenter cancels current audio.
Only observed invalidation can cancel: an unreceived robot exit/loss
cannot be inferred. Robot matching, tolerances, point counts, the 0.5 s
hold and resume decision stay host-owned; APK only plays. Use one batch
for rapid 1-to-4 progress, alongside independent left/right haptics.
Perceived clarity, device output latency and lifecycle behavior require
wearer acceptance on target hardware.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | no |
| Requires peer capability | blueprint_audio_cue_v1 |

## Example

![audio_cue: Point-count progress selects a melody; body-part order is host-owned.](../illustrations/audio_cue.svg)

*Point-count progress selects a melody; body-part order is host-owned.*

### Python

```python
from operator_xr import BlueprintComponent

# Require current peer Hello blueprint_audio_cue_v1; see python/examples/audio_cue.py.
component = BlueprintComponent.audio_cue(
    "align.sound", pulse_binding="align.pulse", notes_binding="align.notes",
    enabled_binding="align.enabled", volume_binding="align.volume",
)
# Establish silent baseline first. Then update pulse+notes atomically.
state = {"align.pulse": 0, "align.notes": [], "align.enabled": True, "align.volume": 0.7}
# Single: pulse=1, notes=["do"]; four: pulse=2, notes=["do","re","mi","fa"].
# Cancel: pulse=3, notes=[]; deviation: pulse=4, notes=["low"].
# Host mute: align.enabled=False; local mute is owned by headset settings.
```

### Rust

```rust
use operator_xr::BlueprintPublisher;
use serde_json::json;
use std::time::{SystemTime, UNIX_EPOCH};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let component = json!({
        "id": "align.sound",
        "type": "audio_cue",
        "bindings": {
            "pulse": "align.pulse",
            "notes": "align.notes",
            "enabled": "align.enabled",
            "volume": "align.volume"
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
        "align.pulse": 0,
        "align.notes": [],
        "align.enabled": true,
        "align.volume": 0.7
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
        "id": "align.sound",
        "type": "audio_cue",
        "bindings": {
            "pulse": "align.pulse",
            "notes": "align.notes",
            "enabled": "align.enabled",
            "volume": "align.volume"
        }
    }]
  })");

  const uint64_t now_ns = std::chrono::duration_cast<std::chrono::nanoseconds>(
      std::chrono::system_clock::now().time_since_epoch()).count();
  publisher.update_values_json(R"({
      "align.pulse": 0,
      "align.notes": [],
      "align.enabled": true,
      "align.volume": 0.7
  })", now_ns);

  // Forward publisher.definition_message_json() / state_message_json() to the bridge.
  return 0;
}
```

## Interface

### Python

```python
BlueprintComponent.audio_cue(
    id,
    *,
    pulse_binding,
    notes_binding,
    enabled=True,
    volume=1.0,
    enabled_binding=None,
    volume_binding=None,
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
    pub component_type: String,             // JSON "type": "audio_cue"
    pub anchor: String,                     // default "world": world
    pub transform: BlueprintTransform,      // position [f64; 3], rotation [f64; 4], scale [f64; 3]
    pub properties: HashMap<String, Value>, // see Properties
    pub bindings: HashMap<String, String>,  // binding name -> state key
    pub user_overridable: bool,             // default false
}
// audio_cue properties: visible, settings_label, enabled, volume
// audio_cue bindings:   visible, pulse, notes, enabled, volume
```

### C++

```cpp
// operator_sdk::BlueprintPublisher (include <operator/operator.hpp>)
void set_blueprint_json(std::string_view blueprint_json);
uint64_t update_values_json(std::string_view values_json, uint64_t timestamp_ns);

// One "components" entry of type "audio_cue" (defaults shown):
{
  "id": "<unique id>",
  "type": "audio_cue",
  "anchor": "world",  // world
  "transform": {"position": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]},
  "properties": {
    "visible": true,       // boolean
    "settings_label": "",  // string
    "enabled": true,       // boolean
    "volume": 1            // number
  },
  "bindings": {
    "visible": "<state key>",  // optional, boolean
    "pulse": "<state key>",    // required, integer
    "notes": "<state key>",    // required, string_array
    "enabled": "<state key>",  // optional, boolean
    "volume": "<state key>"    // optional, number
  },
  "user_overridable": false
}
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| enabled | boolean | default true |  |
| volume | number | default 1 | 0 … 1 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| pulse | integer | required | -9007199254740991 … 9007199254740991, semantics: refresh_token; group batch |
| notes | string_array | required | each item one of do, re, mi, fa, low, length ≤ 4; group batch |
| enabled | boolean | optional |  |
| volume | number | optional | 0 … 1 |

- Binding group `batch`: pulse, notes — bind all or none.

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "audio_cue",
  "type": "audio_cue",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {"pulse": "audio_cue.pulse", "notes": "audio_cue.notes"},
  "user_overridable": false
}
```
