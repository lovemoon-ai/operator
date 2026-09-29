# `menu_item`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Contribute one item to the system-owned hand/controller menu.

Optional item_key explicitly merges identical declarations in this
Blueprint. The first declaration owns the emitted event identity.

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![menu_item: Adds a toggle row to the headset's own menu; clicking it sends an event to the host.](../illustrations/menu_item.svg)

*Adds a toggle row to the headset's own menu; clicking it sends an event to the host.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.menu_item(
    "gripper_toggle",
    title="Gripper",
    action="gripper.toggle",
    value_binding="gripper.enabled",
    available_binding="gripper.ready",
    locked_text="Enable",
    unlocked_text="Disable",
)

state = {"gripper.enabled": False, "gripper.ready": True}
# Clicking emits BlueprintEvent(action="gripper.toggle", value=True).
```

## Python builder

```python
BlueprintComponent.menu_item(id, *, title, action, value_binding, available_binding=None, visible_binding=None, item_key='', locked_text='Enable', unlocked_text='Disable', unavailable_text='Unavailable', user_overridable=None, properties=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| title | string | required |  |
| action | string | required |  |
| item_key | string | default "" |  |
| locked_text | string | default "Enable" |  |
| unlocked_text | string | default "Disable" |  |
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
  "id": "menu_item",
  "type": "menu_item",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "menu_item.value"},
  "user_overridable": true
}
```
