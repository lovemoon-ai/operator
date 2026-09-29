# `controller_help`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Show the mode-owned controller help panel (singleton).

| Attribute | Value |
|---|---|
| Host | external_view |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | yes |

## Example

![controller_help: Shows or hides the XR mode's built-in controller help panel.](../illustrations/controller_help.svg)

*Shows or hides the XR mode's built-in controller help panel.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.controller_help(
    visible_binding="ui.show_help",
    properties={"settings_label": "Controller help"},
)

state = {"ui.show_help": True}
```

## Python builder

```python
BlueprintComponent.controller_help(id='controller_help', *, visible_binding=None, properties=None, user_overridable=None)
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

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "controller_help",
  "type": "controller_help",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {},
  "bindings": {},
  "user_overridable": true
}
```
