# `marker`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Goal or waypoint marker: `sphere`, `ring`, `arrow` or `pin`.

`size` is the marker extent in metres. The bound `position` is an
`[x, y, z]` offset in the component's local frame. An `arrow`
starts at that point and points along the component's local -Z.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world, head, left_controller, right_controller, left_palm, right_palm |
| Headset visibility override | yes |

## Example

![marker: A pin, sphere, ring or arrow marks a goal; its position can move with state.](../illustrations/marker.svg)

*A pin, sphere, ring or arrow marks a goal; its position can move with state.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.marker(
    "goal",
    shape="pin",  # sphere | ring | arrow | pin
    text="Goal A",
    position_binding="nav.goal",
    properties={"size": 0.3, "pulse": True},
)

state = {"nav.goal": [3.0, 0.0, -4.5]}
```

## Python builder

```python
BlueprintComponent.marker(id, *, shape='sphere', text='', anchor='world', transform=None, position_binding=None, color_binding=None, text_binding=None, visible_binding=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| shape | string | default "sphere" | one of sphere, ring, arrow, pin |
| color | color | default "#ffc233" |  |
| size | number | default 0.15 | 0.01 … 2 |
| text | string | default "" |  |
| pulse | boolean | default false |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| position | number_array | optional | length = 3 |
| color | color | optional |  |
| text | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "marker",
  "type": "marker",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
