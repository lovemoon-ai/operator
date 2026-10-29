"""Pure relay policy: focus arbitration, frame shaping and Blueprint rewriting.

Nothing here touches a socket, so every safety rule is unit-testable. The
runtime (``operator_xr.relay.runtime``) only moves bytes according to what
these functions decide.
"""

from __future__ import annotations

import copy
from dataclasses import dataclass, field
from typing import Any, Iterable, Mapping, Sequence

from .._blueprint_spec import PRIMITIVES as _PRIMITIVES, SPEC as _BLUEPRINT_SPEC

#: Controller input values that are axes rather than buttons; their rest value
#: is not zero-accurate, so they never block the "controls released" check.
AXIS_INPUTS = frozenset(("primary_x", "primary_y"))
RELEASE_THRESHOLD = 0.4

FOCUS_LABEL_ID = "operator_relay_focus"
RELAY_BLUEPRINT_ID = "operator_relay"
MAX_COMPONENTS = int(_BLUEPRINT_SPEC["limits"]["components"])
BLUEPRINT_SCHEMA = "operator.blueprint.v1"


SIDES = ("left", "right")


def _invalid_pose() -> dict[str, Any]:
    return {"valid": False, "sample_timestamp_ns": 0, "position": [0.0, 0.0, 0.0], "rotation": [0.0, 0.0, 0.0, 1.0]}


def neutral_frame(
    frame: Mapping[str, Any],
    known_inputs: Mapping[str, Iterable[str]] | None = None,
) -> dict[str, Any]:
    """A frame that cannot drive any robot, in the headset's own vocabulary.

    Controller poses are kept (a robot may render them) but every input value
    is zeroed, exactly like the APK's settings-page input guard. Hands, body
    and motion trackers are withheld, so optical-hand and body deadmen read
    "not tracked" as well.

    The SDK treats a missing ``input`` object, or a missing key inside one, as
    *unknown* and keeps a held input held (no synthetic release). A neutral
    frame therefore always carries an explicit input object whose values zero
    every key in ``known_inputs`` (every key seen on that side so far), and
    synthesizes an untracked controller for a side that has known keys but is
    absent from ``frame``. A robot that saw the grip held always sees it
    released.
    """
    result = copy.deepcopy(dict(frame))
    controllers = result.get("controllers")
    if not isinstance(controllers, dict):
        controllers = {"left": None, "right": None}
        result["controllers"] = controllers
    known_inputs = known_inputs or {}
    for side in SIDES:
        keys = set(known_inputs.get(side, ()))
        state = controllers.get(side)
        if isinstance(state, dict):
            inputs = state.get("input")
            timestamp = 0
            if isinstance(inputs, dict):
                if isinstance(inputs.get("values"), dict):
                    keys.update(str(key) for key in inputs["values"])
                timestamp = inputs.get("sample_timestamp_ns", 0)
            state["input"] = {"sample_timestamp_ns": timestamp, "values": {key: 0.0 for key in sorted(keys)}}
        elif keys:
            controllers[side] = {
                "pose": _invalid_pose(),
                "input": {"sample_timestamp_ns": 0, "values": {key: 0.0 for key in sorted(keys)}},
                "interaction_profile": "",
            }
    result["hands"] = {"left": None, "right": None}
    result["body"] = None
    result["motion_trackers"] = []
    return result


def with_input_presence(frame: dict[str, Any], input_present: Sequence[bool] | None) -> dict[str, Any]:
    """Restore the headset's input-object membership on a decoded frame.

    The SDK's canonical frame JSON always carries a default ``input`` object;
    its snapshot ``input_present`` says which controllers actually sent one.
    Dropping the default where the headset sent none keeps "input unknown"
    unknown for the robot instead of turning it into "everything released".
    ``None`` (no presence information) leaves the frame unchanged.
    """
    if input_present is None:
        return frame
    controllers = frame.get("controllers")
    if not isinstance(controllers, dict):
        return frame
    for side, present in zip(SIDES, input_present):
        state = controllers.get(side)
        if not present and isinstance(state, dict):
            state.pop("input", None)
    return frame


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


#: ``set_focus`` target meaning "every robot at once" (sync mode).
ALL = "*"


class FocusController:
    """Headset-owned control focus over N robots.

    The focus is a *set* of robots. By default it holds one robot at a time;
    with ``sync=True`` the focus cycle also contains "all robots", and every
    robot in the set receives the same headset stream.

    Rules (the relay's safety contract), applied per robot:

    * Only robots in the focus set receive headset frames. Every other robot
      receives nothing, which its own frame watchdog treats as "operator
      gone", exactly as when the APK suspends teleop.
    * Leaving the focus set sends ``release_frames`` neutral frames first, so
      a robot sees a deadman release immediately rather than only after its
      watchdog.
    * Every robot starts *latched*. A robot re-latches when it joins the focus
      set, reconnects, or after an upstream frame gap. While latched it
      receives neutral frames until every controller button is released,
      then the real stream. Robots that stay in the set across a focus change
      keep their state.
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
        sync: bool = False,
        initial: str | None = None,
    ) -> None:
        self.names = tuple(names)
        if not self.names:
            raise ValueError("relay needs at least one robot")
        if len(set(self.names)) != len(self.names):
            raise ValueError("robot names must be unique")
        if ALL in self.names:
            raise ValueError(f"{ALL!r} is reserved for 'all robots'")
        if focus_hand not in {"left", "right"}:
            raise ValueError("focus_hand must be 'left' or 'right'")
        if release_frames < 1:
            raise ValueError("release_frames must be at least 1")
        self.focus_hand = focus_hand
        self.focus_input = focus_input
        self.threshold = float(threshold)
        self.release_frames = int(release_frames)
        self.targets: list[tuple[str, ...]] = [(name,) for name in self.names]
        if sync and len(self.names) > 1:
            self.targets.append(self.names)
        self._index = self._target_index(initial) if initial is not None else 0
        self._latched = {name: True for name in self.names}
        # A button held at startup is not a press edge.
        self._was_pressed = True
        self._last_frame: dict[str, Any] | None = None
        #: Every controller input key seen per side; neutral frames zero them all.
        self._known_inputs: dict[str, set[str]] = {side: set() for side in SIDES}
        self.focus_changes = 0

    def _target_index(self, target: str | Sequence[str]) -> int:
        if target == ALL:
            wanted = self.names
        elif isinstance(target, str):
            if target not in self.names:
                raise ValueError(f"unknown robot {target!r}")
            wanted = (target,)
        else:
            unknown = set(target) - set(self.names)
            if unknown:
                raise ValueError(f"unknown robots {sorted(unknown)}")
            wanted = tuple(name for name in self.names if name in set(target))
        if wanted not in self.targets:
            raise ValueError("focusing several robots needs sync mode")
        return self.targets.index(wanted)

    @property
    def focused(self) -> tuple[str, ...]:
        return self.targets[self._index]

    @property
    def primary(self) -> str:
        """The robot whose video and hand-held UI the headset shows."""
        return self.focused[0]

    @property
    def focus_name(self) -> str:
        return self.primary if len(self.focused) == 1 else "all robots"

    @property
    def position(self) -> tuple[int, int]:
        return self._index, len(self.targets)

    @property
    def latched(self) -> bool:
        return any(self._latched[name] for name in self.focused)

    def is_latched(self, name: str) -> bool:
        return self._latched[name]

    def _ignored_inputs(self) -> tuple[tuple[str, str], ...]:
        return ((self.focus_hand, self.focus_input),) if self.focus_input else ()

    def _release(self, name: str, frame: Mapping[str, Any] | None) -> list[tuple[str, dict[str, Any]]]:
        if frame is None:
            return []
        neutral = neutral_frame(frame, self._known_inputs)
        return [(name, neutral) for _ in range(self.release_frames)]

    def _learn_inputs(self, frame: Mapping[str, Any]) -> None:
        controllers = frame.get("controllers")
        if not isinstance(controllers, Mapping):
            return
        for side in SIDES:
            state = controllers.get(side)
            inputs = state.get("input") if isinstance(state, Mapping) else None
            values = inputs.get("values") if isinstance(inputs, Mapping) else None
            if isinstance(values, Mapping):
                self._known_inputs[side].update(str(key) for key in values)

    def set_focus(self, target: str | Sequence[str]) -> Outgoing:
        index = self._target_index(target)
        out = Outgoing()
        if index == self._index:
            return out
        before, after = set(self.focused), set(self.targets[index])
        for name in self.focused:
            if name not in after:
                out.sends.extend(self._release(name, self._last_frame))
        for name in after - before:
            self._latched[name] = True
        self._index = index
        self.focus_changes += 1
        out.focus_changed = True
        return out

    def next_focus(self) -> Outgoing:
        return self.set_focus(self.targets[(self._index + 1) % len(self.targets)])

    def relatch(self, name: str | None = None) -> None:
        """Re-arm the latch, e.g. after a robot reconnected."""
        for robot in self.names if name is None else (name,):
            if robot in self._latched:
                self._latched[robot] = True

    def on_gap(self) -> Outgoing:
        """Upstream frames stopped: release every focused robot and re-latch."""
        out = Outgoing()
        for name in self.focused:
            out.sends.extend(self._release(name, self._last_frame))
            self._latched[name] = True
        return out

    def on_frame(self, frame: Mapping[str, Any]) -> Outgoing:
        out = Outgoing()
        self._learn_inputs(frame)
        if self.focus_input:
            pressed = input_value(frame, self.focus_hand, self.focus_input) >= self.threshold
            if pressed and not self._was_pressed and len(self.targets) > 1:
                switched = self.next_focus()
                out.sends.extend(switched.sends)
                out.focus_changed = switched.focus_changed
            self._was_pressed = pressed
        forwarded = copy.deepcopy(dict(frame))
        if self.focus_input:
            strip_input(forwarded, self.focus_hand, self.focus_input)
        self._last_frame = forwarded
        released = controls_released(frame, ignore=self._ignored_inputs())
        neutral: dict[str, Any] | None = None
        for name in self.focused:
            if self._latched[name] and released:
                self._latched[name] = False
            if self._latched[name]:
                if neutral is None:
                    neutral = neutral_frame(forwarded, self._known_inputs)
                out.sends.append((name, neutral))
            else:
                out.sends.append((name, forwarded))
        return out


def focus_label(name: str, index: int, count: int, hint: str) -> dict[str, Any]:
    """Head-anchored "who am I controlling" label; ``index``/``count`` over focus targets."""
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
    #: Merged view only: state keys the merged Blueprint binds.
    bound_keys: frozenset[str] = frozenset()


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


#: Separator between a robot name and its own component id / state key in the
#: merged view ("alpha:arm", "alpha:arm.joints").
NAMESPACE_SEPARATOR = ":"
#: Properties that name another component and must follow the id prefix.
_ID_REFERENCE_PROPERTIES = ("placement_target", "item_key", "secondary_item_key", "target_component")
#: System-menu rows that every robot contributes; their titles name the robot.
_TITLED_MENU_PRIMITIVES = frozenset(("menu_item", "menu_select"))
#: World-anchored primitives that live in the operator's own space rather than
#: a robot's scene: host-triggered controller haptics and the pause ghosts of
#: the operator's controllers and hands. They come from the primary robot only
#: (the operator's hands belong to one robot at a time) and are never spread
#: along X, which would move a ghost away from where the hand really was.
OPERATOR_SPACE_PRIMITIVES = frozenset(("audio_cue", "controller_haptic", "controller_model", "hand_model"))


def namespaced(name: str, key: str) -> str:
    return f"{name}{NAMESPACE_SEPARATOR}{key}"


def split_namespace(key: str) -> tuple[str, str] | None:
    name, sep, rest = str(key).partition(NAMESPACE_SEPARATOR)
    return (name, rest) if sep and name and rest else None


@dataclass(frozen=True)
class MergeEntry:
    name: str
    host: str
    blueprint: Mapping[str, Any] | None


def merge_blueprints(
    entries: Sequence[MergeEntry],
    *,
    primary: str,
    asset_port: int,
    label: Mapping[str, Any] | None,
    spacing: float,
    video_robot: str | None,
    relay_revision: int,
) -> RewrittenBlueprint:
    """One relay-owned Blueprint that shows every robot at once.

    * Component ids and bound state keys are prefixed with the robot name, so
      two robots running the same program never collide.
    * World-anchored scenes are spread along X, ``spacing`` metres apart, in
      the given order (centred on the operator).
    * Hand/head-anchored components and singleton primitives (lighting,
      video panel, controller help, ...) come from the ``primary`` robot only,
      so the operator's hands carry one robot's UI, not a pile of them.
    * Operator-space primitives (controller haptics, controller/hand pause
      ghosts) also come from the primary robot only and are not spread.
    * Menu items and selections from every robot share the system menu,
      titled with the robot name.
    * ``robot_model`` assets are proxied exactly as in the focused view.
    """
    components: list[dict[str, Any]] = []
    assets: list[AssetRoute] = []
    bound: set[str] = set()
    singletons: set[str] = set()
    ordered = sorted(entries, key=lambda entry: entry.name != primary)  # primary claims singletons first
    positions = {entry.name: index for index, entry in enumerate(entries)}
    count = len(entries)
    room = MAX_COMPONENTS - (1 if label is not None else 0)
    for entry in ordered:
        if entry.blueprint is None:
            continue
        offset = (positions[entry.name] - (count - 1) / 2.0) * float(spacing)
        for component in entry.blueprint.get("components") or []:
            if not isinstance(component, dict) or len(components) >= room:
                continue
            kind = str(component.get("type"))
            spec = _PRIMITIVES.get(kind)
            if spec is None:
                continue
            anchor = component.get("anchor") or spec.get("default_anchor", "world")
            if spec.get("singleton"):
                if kind in singletons:
                    continue
            if (anchor != "world" or kind in OPERATOR_SPACE_PRIMITIVES) and entry.name != primary:
                continue
            if kind == "video_panel" and entry.name != video_robot:
                continue
            if spec.get("singleton"):
                singletons.add(kind)
            merged = copy.deepcopy(component)
            merged["id"] = namespaced(entry.name, str(component.get("id")))
            bindings = {key: namespaced(entry.name, str(value)) for key, value in (component.get("bindings") or {}).items()}
            merged["bindings"] = bindings
            bound.update(bindings.values())
            properties = dict(component.get("properties") or {})
            for key in _ID_REFERENCE_PROPERTIES:
                if properties.get(key):
                    properties[key] = namespaced(entry.name, str(properties[key]))
            if kind in _TITLED_MENU_PRIMITIVES and properties.get("title"):
                # Every robot's items share the one system menu: say whose it is.
                properties["title"] = f"{entry.name}: {properties['title']}"
            if kind == "robot_model":
                try:
                    assets.append(AssetRoute(
                        sha256=str(properties["asset_sha256"]),
                        size=int(properties["asset_size"]),
                        host=entry.host,
                        port=int(properties["asset_port"]),
                    ))
                except (KeyError, TypeError, ValueError):
                    pass
                else:
                    properties["asset_port"] = int(asset_port)
            merged["properties"] = properties
            if anchor == "world" and spec.get("host") == "node3d" and offset and kind not in OPERATOR_SPACE_PRIMITIVES:
                transform = dict(merged.get("transform") or {})
                position = list(transform.get("position") or [0.0, 0.0, 0.0])
                position[0] = float(position[0]) + offset
                transform["position"] = position
                transform.setdefault("rotation", [0.0, 0.0, 0.0, 1.0])
                transform.setdefault("scale", [1.0, 1.0, 1.0])
                merged["transform"] = transform
            components.append(merged)
    _pin_recenter_target(components, primary)
    if label is not None:
        components.append(dict(label))
    payload = {
        "schema": BLUEPRINT_SCHEMA,
        "blueprint_id": RELAY_BLUEPRINT_ID,
        "revision": relay_revision,
        "components": components,
    }
    return RewrittenBlueprint(payload, assets, frozenset(bound))


def _pin_recenter_target(components: list[dict[str, Any]], primary: str) -> None:
    """Keep the primary's ``input_binding`` recenter aimed at its own robot.

    An empty ``target_component`` means "the only robot_model". The merged
    view holds every robot's models, so the headset would find several and
    disable recentering; pin it to the primary's single model instead.
    """
    prefix = namespaced(primary, "")
    models = [c["id"] for c in components if c.get("type") == "robot_model" and str(c["id"]).startswith(prefix)]
    for component in components:
        if component.get("type") != "input_binding":
            continue
        properties = component.get("properties") or {}
        if not properties.get("target_component") and len(models) == 1:
            component["properties"] = dict(properties, target_component=models[0])


def namespaced_values(name: str, values: Mapping[str, Any], bound: frozenset[str]) -> dict[str, Any]:
    """One robot's state values under its namespace, limited to bound keys."""
    result = {}
    for key, value in values.items():
        merged_key = namespaced(name, str(key))
        if merged_key in bound:
            result[merged_key] = value
    return result
