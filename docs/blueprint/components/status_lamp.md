# `status_lamp`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Coloured status dot with an optional caption, e.g. on a controller.

The bound `state` string selects a colour: `active`, `warning`,
`error` and `inactive` have built-in colours, `colors` maps any
state to a custom colour, and states in `pulse_states` blink at
`pulse_hz`. `radius` is in metres.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world, head, left_controller, right_controller, left_palm, right_palm |
| Headset visibility override | yes |

## Example

![status_lamp: A coloured dot on the controller shows the robot's state; some states pulse.](../illustrations/status_lamp.svg)

*A coloured dot on the controller shows the robot's state; some states pulse.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.status_lamp(
    "robot_status",
    text="Robot",
    anchor="right_controller",
    state_binding="robot.status",
    text_binding="robot.status_text",
    properties={
        "colors": {"connecting": "#3b82f6"},  # custom state colour
        "pulse_states": ["connecting", "warning"],
    },
)

state = {"robot.status": "active", "robot.status_text": "Ready"}
```

## Python builder

```python
BlueprintComponent.status_lamp(id, *, text='', anchor='world', transform=None, state_binding, text_binding=None, visible_binding=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| text | string | default "" |  |
| font_size | integer | default 24 | 8 … 72 |
| pixel_size | number | default 0.001 | 0.0002 … 0.01 |
| radius | number | default 0.012 | 0.003 … 0.05 |
| colors | color_map | default {} |  |
| pulse_states | string_array | default [] |  |
| pulse_hz | number | default 2 | 0.5 … 8 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| state | string | required |  |
| text | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "status_lamp",
  "type": "status_lamp",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {"state": "status_lamp.state"},
  "user_overridable": true
}
```
