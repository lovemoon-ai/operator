# `label`

<!-- Generated from specs/blueprint/v1.json (sha256 0c1823963035b4438ce9873ddb59d15cc556f55f19729e76494a333c8b5963eb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Billboard text attached to the world, head, a controller or a palm.

`text` is the static fallback; a bound `text` or `color` state
value replaces it at runtime. `pixel_size` is metres per font pixel.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world, head, left_controller, right_controller, left_palm, right_palm |
| Headset visibility override | yes |

## Python builder

```python
BlueprintComponent.label(id, *, text='', anchor='world', transform=None, text_binding=None, visible_binding=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| text | string | default "" |  |
| font_size | integer | default 32 | 8 … 96 |
| pixel_size | number | default 0.0015 | 0.0002 … 0.01 |
| outline_size | integer | default 6 | 0 … 24 |
| no_depth_test | boolean | default true |  |
| color | color | default "#ffffff" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| text | string | optional |  |
| color | color | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "label",
  "type": "label",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
