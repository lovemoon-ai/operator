# `path`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Polyline such as a planned route drawn on the ground.

`points` and the bound `points` state value are flat
`[x0, y0, z0, x1, y1, z1, ...]` lists of at most 2048 points in the
component's local XR frame (metres, Y up). `width` is in metres.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![path: A route drawn as a tube on the floor, updated from a list of points.](../illustrations/path.svg)

*A route drawn as a tube on the floor, updated from a list of points.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.path(
    "route",
    points_binding="nav.route",
    properties={"width": 0.08, "color": "#33ccff"},
)

# Flat [x0, y0, z0, x1, y1, z1, ...] in metres, Y up.
state = {"nav.route": [0.0, 0.02, 0.0,  0.8, 0.02, -1.5,  2.4, 0.02, -2.6,  3.0, 0.02, -4.5]}
```

## Python builder

```python
BlueprintComponent.path(id, *, points=(), points_binding=None, color_binding=None, visible_binding=None, transform=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| points | number_array | default [] | length ≤ 6144 |
| color | color | default "#33ccff" |  |
| width | number | default 0.05 | 0.005 … 0.5 |
| closed | boolean | default false |  |
| no_depth_test | boolean | default false |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| points | number_array | optional | length ≤ 6144 |
| color | color | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "path",
  "type": "path",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
