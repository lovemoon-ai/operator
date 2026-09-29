# `model_lighting`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

One shadow-free key/fill rig per Blueprint, lighting robot_model only.

Configure key/fill energy and colors in properties. The transform's
rotation rotates both light directions; position has no effect.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Python builder

```python
BlueprintComponent.model_lighting(id='lighting', *, visible_binding=None, key_energy_binding=None, fill_energy_binding=None, transform=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| key_energy | number | default 1.6 | 0 … 4 |
| fill_energy | number | default 0.6 | 0 … 2 |
| key_color | color | default "#fff4e8" |  |
| fill_color | color | default "#d7e7ff" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| key_energy | number | optional | 0 … 4 |
| fill_energy | number | optional | 0 … 2 |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "model_lighting",
  "type": "model_lighting",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
