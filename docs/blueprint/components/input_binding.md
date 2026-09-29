# `input_binding`

<!-- Generated from specs/blueprint/v1.json (sha256 0ce60d8ad3b736adb55b98b56a7be0bc30ca901d5a03996d4e254f007077bc09) and python/operator_xr/blueprint.py by scripts/generate_blueprint_docs.py. Do not edit. -->

Both physical triggers held continuously -> action with a request ID.

Echo the string event.value in acknowledged_request_binding and publish
success atomically. Only a matching successful acknowledgement causes
confirmation haptics. The headset owns timing and input arbitration.

| Attribute | Value |
|---|---|
| Host | node3d |
| Singleton | yes |
| Default anchor | world |
| Allowed anchors | world |
| Headset visibility override | no |

## Example

![input_binding: Hold both triggers for a confirmed action; the controllers buzz when the host acknowledges it.](../illustrations/input_binding.svg)

*Hold both triggers for a confirmed action; the controllers buzz when the host acknowledges it.*

```python
from operator_xr import BlueprintComponent

component = BlueprintComponent.input_binding(
    "reset_hold",
    action="robot.reset",
    available_binding="reset.available",
    required_binding="reset.required",
    acknowledged_request_binding="reset.ack",
    success_binding="reset.ok",
    target_component="robot",
    hold_seconds=1.0,
)

# After handling the event, echo its request ID with the result:
state = {"reset.available": True, "reset.required": False,
         "reset.ack": "req-7f3a", "reset.ok": True}
```

## Python builder

```python
BlueprintComponent.input_binding(id, *, action, available_binding, required_binding, acknowledged_request_binding, success_binding, message_binding=None, target_component='', hold_seconds=1.0, ack_timeout_seconds=3.0)
```

## Properties

| Name | Type | Required / default | Constraints |
|---|---|---|---|
| visible | boolean | default true |  |
| settings_label | string | default "" |  |
| gesture | string | default "dual_trigger_hold" |  |
| action | string | required |  |
| hold_seconds | number | default 1 | 0.5 … 5 |
| ack_timeout_seconds | number | default 3 | 0.5 … 10 |
| target_component | string | default "" |  |

## State bindings

| Name | Type | Required | Constraints |
|---|---|---|---|
| visible | boolean | optional |  |
| available | boolean | required |  |
| required | boolean | required |  |
| acknowledged_request | string | required |  |
| success | boolean | required |  |
| message | string | optional |  |

## Events

A `BlueprintEvent` carries the value of the named property as its action.

| Event | Action property | Value type |
|---|---|---|
| action | action | string |

## Minimal declaration

Required fields only; values are placeholders.

```json
{
  "id": "input_binding",
  "type": "input_binding",
  "anchor": "world",
  "transform": {"position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0], "scale": [1.0, 1.0, 1.0]},
  "properties": {"action": "example_action"},
  "bindings": {"available": "input_binding.available", "required": "input_binding.required", "acknowledged_request": "input_binding.acknowledged_request", "success": "input_binding.success"},
  "user_overridable": false
}
```
