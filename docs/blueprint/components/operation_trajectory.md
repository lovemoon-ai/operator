# `operation_trajectory`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Show the mode-owned end-effector trajectory trail (singleton).

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![operation_trajectory: Leaves a fading trail behind the tracked end-effector.](../illustrations/operation_trajectory.svg)

*Leaves a fading trail behind the tracked end-effector.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.operation_trajectory(
    visible_binding="ui.show_trail",
    properties={"settings_label": "Operation trajectory"},
)

state = {"ui.show_trail": True}
```

## Python builder

```python
BlueprintComponent.operation_trajectory(id='operation_trajectory', *, visible_binding=None, properties=None, user_overridable=None)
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
  "id": "operation_trajectory",
  "type": "operation_trajectory",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
