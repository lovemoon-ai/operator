from operator_xr import BlueprintComponent

component = BlueprintComponent.text_input(
    "prompt",
    title="Prompt",
    action="prompt.submit",
    value_binding="prompt.text",
    available_binding="prompt.ready",
    placeholder="Type a prompt",
    max_length=200,
)


def on_event(action: str, value: str) -> dict:
    """Send emits BlueprintEvent(action="prompt.submit", value=<typed text>)."""
    if action != "prompt.submit":
        return {}
    text = value.strip()[:200]  # the host owns trimming and validation
    return {"prompt.text": text} if text else {}


# Echo the accepted text back so the menu row shows it.
state = {"prompt.ready": True, **on_event("prompt.submit", "  walk forward two steps ")}
