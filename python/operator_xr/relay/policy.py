"""Pure relay policy: focus arbitration, frame shaping and Blueprint rewriting.

Nothing here touches a socket, so every safety rule is unit-testable. The
runtime (``operator_xr.relay.runtime``) only moves bytes according to what
these functions decide.
"""

from __future__ import annotations

import copy
from dataclasses import dataclass, field
from typing import Any, Iterable, Mapping, Sequence

from .._blueprint_spec import SPEC as _BLUEPRINT_SPEC

#: Controller input values that are axes rather than buttons; their rest value
#: is not zero-accurate, so they never block the "controls released" check.
AXIS_INPUTS = frozenset(("primary_x", "primary_y"))
RELEASE_THRESHOLD = 0.4

FOCUS_LABEL_ID = "operator_relay_focus"
RELAY_BLUEPRINT_ID = "operator_relay"
MAX_COMPONENTS = int(_BLUEPRINT_SPEC["limits"]["components"])
BLUEPRINT_SCHEMA = "operator.blueprint.v1"


def neutral_frame(frame: Mapping[str, Any]) -> dict[str, Any]:
    """A frame that cannot drive any robot, in the headset's own vocabulary.

    Controller poses are kept (a robot may render them) but every input value
    is zeroed, exactly like the APK's settings-page input guard. Hands, body
    and motion trackers are withheld, so optical-hand and body deadmen read
    "not tracked" as well.
    """
    result = copy.deepcopy(dict(frame))
    controllers = result.get("controllers")
    if isinstance(controllers, dict):
        for side in ("left", "right"):
            state = controllers.get(side)
            if isinstance(state, dict):
                inputs = state.get("input")
                if isinstance(inputs, dict) and isinstance(inputs.get("values"), dict):
                    inputs["values"] = {key: 0.0 for key in inputs["values"]}
    result["hands"] = {"left": None, "right": None}
    result["body"] = None
    result["motion_trackers"] = []
    return result


def input_value(frame: Mapping[str, Any], hand: str, name: str) -> float:
    controllers = frame.get("controllers")
    if not isinstance(controllers, Mapping):
        return 0.0
    state = controllers.get(hand)
    if not isinstance(state, Mapping):
        return 0.0
    inputs = state.get("input")
    values = inputs.get("values") if isinstance(inputs, Mapping) else None
    if not isinstance(values, Mapping):
        return 0.0
    try:
        return float(values.get(name, 0.0))
    except (TypeError, ValueError):
        return 0.0


def controls_released(frame: Mapping[str, Any], *, ignore: Iterable[tuple[str, str]] = ()) -> bool:
    """True when no controller button (grip, trigger, face buttons) is held."""
    ignored = set(ignore)
    controllers = frame.get("controllers")
    if not isinstance(controllers, Mapping):
        return True
    for side in ("left", "right"):
        state = controllers.get(side)
        if not isinstance(state, Mapping):
            continue
        inputs = state.get("input")
        values = inputs.get("values") if isinstance(inputs, Mapping) else None
        if not isinstance(values, Mapping):
            continue
        for key, value in values.items():
            if key in AXIS_INPUTS or (side, key) in ignored:
                continue
            try:
                if float(value) >= RELEASE_THRESHOLD:
                    return False
            except (TypeError, ValueError):
                continue
    return True


def strip_input(frame: dict[str, Any], hand: str, name: str) -> dict[str, Any]:
    """Zero one input in place: the relay's focus button never reaches a robot."""
    controllers = frame.get("controllers")
    if isinstance(controllers, dict):
        state = controllers.get(hand)
        if isinstance(state, dict):
            inputs = state.get("input")
            if isinstance(inputs, dict) and isinstance(inputs.get("values"), dict):
                if name in inputs["values"]:
                    inputs["values"] = dict(inputs["values"], **{name: 0.0})
    return frame


@dataclass
class Outgoing:
    """What the runtime sends for one headset frame."""

    #: (robot, frame) pairs to send, in order.
    sends: list[tuple[str, dict[str, Any]]] = field(default_factory=list)
    #: Set when focus changed while handling this frame.
    focus_changed: bool = False


class FocusController:
    """Headset-owned control focus over N robots.

    Rules (the relay's safety contract):

    * Only the focused robot receives headset frames. Every other robot
      receives nothing, which its own frame watchdog treats as "operator
      gone", exactly as when the APK suspends teleop.
    * Losing focus sends ``release_frames`` neutral frames first, so a robot
      sees a deadman release immediately rather than only after its watchdog.
    * The focused robot starts *latched*, and re-latches after a focus change,
      a reconnect or an upstream frame gap: it receives neutral frames until
      every controller button is released, then the real stream.
    * The focus button itself is zeroed in every forwarded frame.
    """

    def __init__(
        self,
        names: Sequence[str],
        *,
        focus_hand: str = "left",
        focus_input: str | None = "by_button",
        threshold: float = 0.5,
        release_frames: int = 3,
    ) -> None:
        self.names = tuple(names)
        if not self.names:
            raise ValueError("relay needs at least one robot")
        if len(set(self.names)) != len(self.names):
            raise ValueError("robot names must be unique")
        if focus_hand not in {"left", "right"}:
            raise ValueError("focus_hand must be 'left' or 'right'")
        if release_frames < 1:
            raise ValueError("release_frames must be at least 1")
        self.focus_hand = focus_hand
        self.focus_input = focus_input
        self.threshold = float(threshold)
        self.release_frames = int(release_frames)
        self._index = 0
        self.latched = True
        # A button held at startup is not a press edge.
        self._was_pressed = True
        self._last_frame: dict[str, Any] | None = None
        self.focus_changes = 0

    @property
    def focused(self) -> str:
        return self.names[self._index]

    def _ignored_inputs(self) -> tuple[tuple[str, str], ...]:
        return ((self.focus_hand, self.focus_input),) if self.focus_input else ()

    def _release(self, name: str, frame: Mapping[str, Any] | None) -> list[tuple[str, dict[str, Any]]]:
        if frame is None:
            return []
        neutral = neutral_frame(frame)
        return [(name, neutral) for _ in range(self.release_frames)]

    def set_focus(self, name: str) -> Outgoing:
        if name not in self.names:
            raise ValueError(f"unknown robot {name!r}")
        out = Outgoing()
        if name == self.focused:
            return out
        out.sends.extend(self._release(self.focused, self._last_frame))
        self._index = self.names.index(name)
        self.latched = True
        self.focus_changes += 1
        out.focus_changed = True
        return out

    def next_focus(self) -> Outgoing:
        return self.set_focus(self.names[(self._index + 1) % len(self.names)])

    def relatch(self, name: str | None = None) -> None:
        """Re-arm the latch, e.g. after the focused robot reconnected."""
        if name is None or name == self.focused:
            self.latched = True

    def on_gap(self) -> Outgoing:
        """Upstream frames stopped: release the focused robot and re-latch."""
        out = Outgoing(sends=self._release(self.focused, self._last_frame))
        self.latched = True
        return out

    def on_frame(self, frame: Mapping[str, Any]) -> Outgoing:
        out = Outgoing()
        if self.focus_input:
            pressed = input_value(frame, self.focus_hand, self.focus_input) >= self.threshold
            if pressed and not self._was_pressed and len(self.names) > 1:
                switched = self.next_focus()
                out.sends.extend(switched.sends)
                out.focus_changed = switched.focus_changed
            self._was_pressed = pressed
        forwarded = copy.deepcopy(dict(frame))
        if self.focus_input:
            strip_input(forwarded, self.focus_hand, self.focus_input)
        self._last_frame = forwarded
        if self.latched:
            if controls_released(frame, ignore=self._ignored_inputs()):
                self.latched = False
                out.sends.append((self.focused, forwarded))
            else:
                out.sends.append((self.focused, neutral_frame(forwarded)))
        else:
            out.sends.append((self.focused, forwarded))
        return out


def focus_label(name: str, index: int, count: int, hint: str) -> dict[str, Any]:
    text = f"Controlling: {name} ({index + 1}/{count})"
    if hint and count > 1:
        text += f"  ·  {hint}"
    return {
        "id": FOCUS_LABEL_ID,
        "type": "label",
        "anchor": "head",
        "transform": {
            "position": [0.0, 0.22, -0.9],
            "rotation": [0.0, 0.0, 0.0, 1.0],
            "scale": [1.0, 1.0, 1.0],
        },
        "properties": {"text": text, "font_size": 28},
        "bindings": {},
        "user_overridable": False,
    }


@dataclass(frozen=True)
class AssetRoute:
    sha256: str
    size: int
    host: str
    port: int


@dataclass
class RewrittenBlueprint:
    payload: dict[str, Any]
    assets: list[AssetRoute]


def rewrite_blueprint(
    blueprint: Mapping[str, Any] | None,
    *,
    robot_host: str,
    asset_port: int,
    label: Mapping[str, Any] | None,
    allow_video_panel: bool,
    relay_revision: int,
) -> RewrittenBlueprint:
    """Turn the focused robot's Blueprint into what the headset should see.

    * ``robot_model`` assets are served by the relay's proxy: their
      ``asset_port`` is rewritten and the original (host, port) recorded.
    * ``video_panel`` is dropped when the robot's video cannot be relayed, so
      the headset never shows another robot's picture under this one's UI.
    * The focus label is appended when there is room.
    * A robot without a Blueprint gets a relay-owned one with only the label.

    The robot's ``blueprint_id``/``revision`` are preserved so its own
    ``BlueprintState`` and events stay valid end to end.
    """
    if blueprint is None:
        components = [dict(label)] if label is not None else []
        return RewrittenBlueprint(
            {
                "schema": BLUEPRINT_SCHEMA,
                "blueprint_id": RELAY_BLUEPRINT_ID,
                "revision": relay_revision,
                "components": components,
            },
            [],
        )
    payload = copy.deepcopy(dict(blueprint))
    components = []
    assets: list[AssetRoute] = []
    for component in payload.get("components") or []:
        if not isinstance(component, dict):
            continue
        kind = component.get("type")
        if kind == "video_panel" and not allow_video_panel:
            continue
        if kind == "robot_model":
            properties = dict(component.get("properties") or {})
            try:
                assets.append(
                    AssetRoute(
                        sha256=str(properties["asset_sha256"]),
                        size=int(properties["asset_size"]),
                        host=robot_host,
                        port=int(properties["asset_port"]),
                    )
                )
            except (KeyError, TypeError, ValueError):
                pass  # the headset rejects an incomplete model on its own
            else:
                properties["asset_port"] = int(asset_port)
                component = dict(component, properties=properties)
        components.append(component)
    if label is not None and len(components) < MAX_COMPONENTS:
        ids = {component.get("id") for component in components}
        if label["id"] not in ids:
            components.append(dict(label))
    payload["components"] = components
    return RewrittenBlueprint(payload, assets)


def union_streams(requests: Iterable[Sequence[str]], default: Sequence[str]) -> tuple[str, ...]:
    streams: list[str] = []
    for request in requests:
        for stream in request:
            if stream not in streams:
                streams.append(stream)
    return tuple(streams) or tuple(default)


_EMPTY_STREAMS = {
    "head": lambda: None,
    "controllers": lambda: {"left": None, "right": None},
    "hands": lambda: {"left": None, "right": None},
    "body": lambda: None,
    "motion_trackers": lambda: [],
}


def restrict_streams(frame: Mapping[str, Any], streams: Iterable[str]) -> dict[str, Any]:
    """Keep only the streams one robot requested in its ``xr_stream``.

    Data flows only to the host that declared it: a robot that did not ask
    for body tracking never receives the operator's body pose just because
    another robot behind the same relay did.
    """
    wanted = set(streams)
    result = dict(frame)
    for name, empty in _EMPTY_STREAMS.items():
        if name not in wanted:
            result[name] = empty()
    return result
