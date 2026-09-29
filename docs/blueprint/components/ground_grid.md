# `ground_grid`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Transparent XZ floor grid; dimensions/spacing/line width are metres.

`placement_target` shares a robot component's local recenter offset,
not its animated base pose. Set the grid's transform to the desired
ground origin; it stays stationary as the robot walks or jumps.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![ground_grid: A metre-scaled floor grid that stays put while the robot walks.](../illustrations/ground_grid.svg)

*A metre-scaled floor grid that stays put while the robot walks.*

```python
from operator_xr import BlueprintComponent, BlueprintTransform

component = BlueprintComponent.ground_grid(
    "floor",
    placement_target="robot",  # moves with the robot's recenter
    transform=BlueprintTransform(position=(0.0, 0.0, 0.0)),
    properties={"size": 6.0, "spacing": 0.5, "major_every": 4},
)

state = {}
```

## Python builder

```python
BlueprintComponent.ground_grid(id='ground', *, placement_target='', visible_binding=None, transform=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| size | number | default 8 | 1 … 40 |
| spacing | number | default 0.5 | 0.1 … 5 |
| major_every | integer | default 5 | 2 … 10 |
| line_width | number | default 0.01 | 0.001 … 0.05 |
| color | color | default "#8094aa66" |  |
| major_color | color | default "#b7cee099" |  |
| placement_target | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "ground_grid",
  "type": "ground_grid",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
