# `dense_map`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Headset view of the host's dense map point cloud.

Map content arrives on the host's media_down result stream, never in
Blueprint state. `display` is `world` (1:1 at the host-supplied
map transform) or `minimap` (scaled by `scale`, `distance`
metres ahead of and `height_below_head` metres below the viewer).

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Python builder

```python
BlueprintComponent.dense_map(id='dense_map', *, display='world', display_binding=None, visible_binding=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| display | string | default "world" | one of world, minimap |
| scale | number | default 0.2 | 0.01 … 1 |
| distance | number | default 1.0 | 0.2 … 5 |
| height_below_head | number | default 0.3 | -1 … 2 |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| display | string | optional |  |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "dense_map",
  "type": "dense_map",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
