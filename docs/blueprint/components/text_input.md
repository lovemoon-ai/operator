# `text_input`

<!-- Generated from specs/blueprint/v1.json (sha256 0c1823963035b4438ce9873ddb59d15cc556f55f19729e76494a333c8b5963eb) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Contribute a free-text prompt row to the system-owned menu.

Selecting the row opens an in-headset editor with a virtual keyboard.
Submitting emits `action` with the entered text as a string value.
The headset drops empty submissions and caps input at `max_length`
characters; the host should still trim and validate the text, then
echo the accepted text through `value_binding` (the row shows it, or
`placeholder` while it is empty).

| Attribute | Value |
|---|---|
| Host | system_menu |
| Singleton | no |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Python builder

```python
BlueprintComponent.text_input(id, *, title, action, value_binding, available_binding=None, visible_binding=None, item_key='', placeholder='', max_length=200, submit_text='Send', user_overridable=None, properties=None)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| title | string | required |  |
| action | string | required |  |
| item_key | string | default "" |  |
| placeholder | string | default "" |  |
| max_length | integer | default 200 | 1 … 4000 |
| submit_text | string | default "Send" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| value | string | required |  |
| available | boolean | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | string |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "text_input",
  "type": "text_input",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"title": "example_title", "action": "example_action"},
  "bindings": {"value": "text_input.value"},
  "user_overridable": true
}
```
