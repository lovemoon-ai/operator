# `fingertip_tactile`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Per-fingertip tactile feedback drawn on the operator's tracked hands.

Each hand's bindings map `normal`, `tangential`, `direction`,
`proximity` (5 numbers) and `status` (5 integers) to state keys;
at least one complete hand is required. The optional `sample`
binding is a freshness token: tactile age refreshes only when it changes.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![fingertip_tactile: Robot touch sensors light up on your own tracked fingertips.](../illustrations/fingertip_tactile.svg)

*Robot touch sensors light up on your own tracked fingertips.*

```python
from operator_xr import BlueprintComponent

channels = ("normal", "tangential", "direction", "proximity", "status")
component = BlueprintComponent.fingertip_tactile(
    "touch",
    left_bindings={name: f"tactile.left.{name}" for name in channels},
    sample_binding="tactile.seq",
)

state = {  # thumb, index, middle, ring, little
    "tactile.left.normal": [0.9, 0.6, 0.3, 0.1, 0.0],
    "tactile.left.tangential": [0.4, 0.2, 0.0, 0.0, 0.0],
    "tactile.left.direction": [0.0, 90.0, 0.0, 0.0, 0.0],
    "tactile.left.proximity": [0.0, 0.0, 0.2, 0.5, 0.8],
    "tactile.left.status": [1, 1, 1, 1, 1],
    "tactile.seq": 5812,
}
```

## Python builder

```python
BlueprintComponent.fingertip_tactile(id, *, left_bindings=None, right_bindings=None, sample_binding=None, visible_binding=None, properties=None, user_overridable=None)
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
| left_normal | number_array | optional | length = 5; group left_hand |
| left_tangential | number_array | optional | length = 5; group left_hand |
| left_direction | number_array | optional | length = 5; group left_hand |
| left_proximity | number_array | optional | length = 5; group left_hand |
| left_status | integer_array | optional | length = 5; group left_hand |
| right_normal | number_array | optional | length = 5; group right_hand |
| right_tangential | number_array | optional | length = 5; group right_hand |
| right_direction | number_array | optional | length = 5; group right_hand |
| right_proximity | number_array | optional | length = 5; group right_hand |
| right_status | integer_array | optional | length = 5; group right_hand |
| sample | integer | optional | ≥ 0, semantics: refresh_token |

- Binding group `left_hand`: left_normal, left_tangential, left_direction, left_proximity, left_status — bind all or none.
- Binding group `right_hand`: right_normal, right_tangential, right_direction, right_proximity, right_status — bind all or none.
- At least one complete binding group is required.

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "fingertip_tactile",
  "type": "fingertip_tactile",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {"left_normal": "fingertip_tactile.left_normal", "left_tangential": "fingertip_tactile.left_tangential", "left_direction": "fingertip_tactile.left_direction", "left_proximity": "fingertip_tactile.left_proximity", "left_status": "fingertip_tactile.left_status"},
  "user_overridable": true
}
```
