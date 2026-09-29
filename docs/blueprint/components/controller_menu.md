# `controller_menu`

<!-- Generated from specs/blueprint/v1.json (sha256 0c1823963035b4438ce9873ddb59d15cc556f55f19729e76494a333c8b5963eb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Compatibility declaration; contributes rows to the system menu.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | yes |
| Default anchor | left_controller |
| Allowed anchors | left_controller |
| Headset visibility override | yes |

## Python builder

```python
BlueprintComponent.controller_menu(id, *, title, action, value_binding, available_binding=None, visible_binding=None, locked_text='Unlock', unlocked_text='Lock', unavailable_text='Unavailable', secondary_action='', secondary_text='', secondary_available_binding=None, detail_binding=None, properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| title | string | required |  |
| action | string | required |  |
| locked_text | string | default "Unlock" |  |
| unlocked_text | string | default "Lock" |  |
| unavailable_text | string | default "Unavailable" |  |
| secondary_action | string | default "" |  |
| secondary_text | string | default "" |  |
| item_key | string | default "" |  |
| secondary_item_key | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | boolean | required |  |
| available | boolean | optional |  |
| secondary_available | boolean | optional |  |
| detail | string | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | boolean |
| secondary_action | secondary_action | boolean |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "controller_menu",
  "type": "controller_menu",
  "anchor": "left_controller",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "controller_menu.value"},
  "user_overridable": true
}
```
