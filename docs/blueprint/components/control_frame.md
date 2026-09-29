# `control_frame`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Show the mode-owned per-hand control-frame gizmos (singleton).

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![control_frame: Draws the control axes on each hand so you can see how your motion is mapped.](../illustrations/control_frame.svg)

*Draws the control axes on each hand so you can see how your motion is mapped.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.control_frame(
    properties={"settings_label": "Control frame"},
)

state = {}
```

## Python builder

```python
BlueprintComponent.control_frame(id='control_frame', *, visible_binding=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "control_frame",
  "type": "control_frame",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
