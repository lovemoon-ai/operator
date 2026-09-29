# `video_panel`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Show the mode-owned first-person video view (singleton).

Blueprint controls visibility, `follow_camera` and `distance`
(metres); video transport is unaffected. Optional status and
performance bindings decorate the panel with host-supplied text.

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![video_panel: Shows the robot's camera feed on a panel that follows your gaze.](../illustrations/video_panel.svg)

*Shows the robot's camera feed on a panel that follows your gaze.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.video_panel(
    follow_camera=True,
    status_state_binding="rec.state",
    status_text_binding="rec.text",
    system_performance_text_binding="perf.text",
    properties={"distance": 2.5},
)

state = {"rec.state": "error", "rec.text": "REC 00:42", "perf.text": "72 fps · 18 ms"}
```

## Python builder

```python
BlueprintComponent.video_panel(id='video_panel', *, follow_camera=True, visible_binding=None, follow_camera_binding=None, system_performance_text_binding=None, status_state_binding=None, status_text_binding=None, properties=None, user_overridable=None)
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
