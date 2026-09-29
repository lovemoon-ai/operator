# `palm_menu`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Compatibility declaration; contributes one row to the system menu.

Equivalent to `menu_item`: the legacy palm anchor no longer positions
a panel. Selecting the row emits `action` with the toggled value.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | left_palm |
| Allowed anchors | left_palm, right_palm |
| Headset visibility override | yes |

## Example

![palm_menu: Legacy form: open your palm and tap the row with the other hand's index finger.](../illustrations/palm_menu.svg)

*Legacy form: open your palm and tap the row with the other hand's index finger.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.palm_menu(
    "teleop_lock",
    title="Teleop",
    action="teleop.lock",
    value_binding="teleop.unlocked",
    anchor="left_palm",
)

state = {"teleop.unlocked": False}
# Touching "Unlock" emits BlueprintEvent(action="teleop.lock", value=True).
```

## Python builder

```python
BlueprintComponent.palm_menu(id, *, title, action, value_binding, anchor='left_palm', available_binding=None, visible_binding=None, locked_text='Unlock', unlocked_text='Lock', unavailable_text='Unavailable', properties=None, user_overridable=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| title | string | required |  |
| action | string | required |  |
| item_key | string | default "" |  |
| locked_text | string | default "Unlock" |  |
| unlocked_text | string | default "Lock" |  |
| unavailable_text | string | default "Unavailable" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | boolean | required |  |
| available | boolean | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | boolean |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "palm_menu",
  "type": "palm_menu",
  "anchor": "left_palm",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "palm_menu.value"},
  "user_overridable": true
}
```
