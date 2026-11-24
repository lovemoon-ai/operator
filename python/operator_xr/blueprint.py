"""Declarative Blueprint API shared by every Operator XR mode."""

from __future__ import annotations

from dataclasses import dataclass, field
import json
import math
import re
import threading
import time
from types import MappingProxyType
from typing import Any, Callable, Iterator, Mapping

from ._blueprint_spec import (
    ANCHORS as SUPPORTED_ANCHORS,
    LIMITS,
    PRIMITIVES,
    SPEC,
    SPEC_SHA256,
    WIRE,
)

BLUEPRINT_SCHEMA = WIRE["blueprint_schema"]
BLUEPRINT_STATE_SCHEMA = WIRE["state_schema"]
BLUEPRINT_EVENT_SCHEMA = WIRE["event_schema"]
SUPPORTED_PRIMITIVES = frozenset(PRIMITIVES)
_TRANSFORM_SPEC = SPEC["transform"]
#: Hello capability of a headset that renders ``controller_haptic``.
BLUEPRINT_CONTROLLER_HAPTIC_CAPABILITY = str(
    PRIMITIVES["controller_haptic"]["peer_capability"]
)
#: Hello capability of a headset that implements the bare-hand operation
#: primitives ``countdown``, ``menu_action`` and ``hand_joystick``. Check it in
#: ``XrSession.stats().peer_capabilities``.
BLUEPRINT_HAND_OPS_CAPABILITY = str(PRIMITIVES["menu_action"]["peer_capability"])


def primitive_peer_capability(component_type: str) -> str | None:
    """Hello capability a connected headset needs to receive ``component_type``.

    ``None`` means every ``blueprint_v1`` headset receives it. The bridge strips
    components whose capability the current peer did not advertise.
    """
    value = PRIMITIVES[component_type].get("peer_capability")
    return None if value is None else str(value)


def _primitive_default_anchor(component_type: str) -> str:
    return str(PRIMITIVES[component_type]["default_anchor"])


def _primitive_property_default(component_type: str, property_name: str) -> Any:
    return PRIMITIVES[component_type]["properties"][property_name]["default"]


_LABEL_DEFAULT_ANCHOR = _primitive_default_anchor("label")
_LABEL_DEFAULT_TEXT = str(_primitive_property_default("label", "text"))
_STATUS_LAMP_DEFAULT_ANCHOR = _primitive_default_anchor("status_lamp")
_STATUS_LAMP_DEFAULT_TEXT = str(_primitive_property_default("status_lamp", "text"))
_PALM_MENU_DEFAULT_ANCHOR = _primitive_default_anchor("palm_menu")
_PALM_MENU_LOCKED_TEXT = str(_primitive_property_default("palm_menu", "locked_text"))
_PALM_MENU_UNLOCKED_TEXT = str(_primitive_property_default("palm_menu", "unlocked_text"))
_PALM_MENU_UNAVAILABLE_TEXT = str(
    _primitive_property_default("palm_menu", "unavailable_text")
)
_FINGERTIP_TACTILE_DEFAULT_ANCHOR = _primitive_default_anchor("fingertip_tactile")
_FINGERTIP_TACTILE_REFRESH_BINDING = next(
    name
    for name, field_spec in PRIMITIVES["fingertip_tactile"]["bindings"].items()
    if field_spec.get("semantics") == "refresh_token"
)
_VIDEO_PANEL_FOLLOW_CAMERA = bool(
    _primitive_property_default("video_panel", "follow_camera")
)
_MARKER_DEFAULT_ANCHOR = _primitive_default_anchor("marker")
_MARKER_DEFAULT_SHAPE = str(_primitive_property_default("marker", "shape"))
_MARKER_DEFAULT_TEXT = str(_primitive_property_default("marker", "text"))
_DENSE_MAP_DEFAULT_DISPLAY = str(_primitive_property_default("dense_map", "display"))
# The contract language has no enums. The headset falls back to the default
# for unknown values; authoring helpers reject them early.
_MARKER_SHAPES = ("sphere", "ring", "arrow", "pin")
_DENSE_MAP_DISPLAYS = ("world", "minimap")
_MENU_ACTION_STYLES = tuple(PRIMITIVES["menu_action"]["properties"]["style"]["enum"])
_HAND_JOYSTICK_MODES = tuple(PRIMITIVES["hand_joystick"]["properties"]["mode"]["enum"])


def _default_position() -> tuple[float, float, float]:
    values = _TRANSFORM_SPEC["position"]["default"]
    return (float(values[0]), float(values[1]), float(values[2]))


def _default_rotation() -> tuple[float, float, float, float]:
    values = _TRANSFORM_SPEC["rotation"]["default"]
    return (
        float(values[0]),
        float(values[1]),
        float(values[2]),
        float(values[3]),
    )


def _default_scale() -> tuple[float, float, float]:
    values = _TRANSFORM_SPEC["scale"]["default"]
    return (float(values[0]), float(values[1]), float(values[2]))


def _mapping(value: Mapping[str, Any] | None) -> Mapping[str, Any]:
    return MappingProxyType(dict(value or {}))


def _is_number(value: Any) -> bool:
    try:
        return (
            isinstance(value, (int, float))
            and not isinstance(value, bool)
            and math.isfinite(float(value))
        )
    except OverflowError:
        return False


def _is_color_string(value: Any) -> bool:
    return isinstance(value, str) and re.fullmatch(
        r"#[0-9a-fA-F]{3}(?:[0-9a-fA-F]|[0-9a-fA-F]{3}|[0-9a-fA-F]{5})?",
        value,
    ) is not None


def _is_integer_value(value: Any) -> bool:
    return _is_number(value) and float(value).is_integer()


def _is_wire_integer(value: Any) -> bool:
    return (
        isinstance(value, int)
        and not isinstance(value, bool)
        and 0 <= value <= int(LIMITS["wire_integer_max"])
    )


def _matches_type(value: Any, value_type: str) -> bool:
    if value_type == "boolean":
        return isinstance(value, bool)
    if value_type == "string":
        return isinstance(value, str)
    if value_type == "integer":
        return _is_integer_value(value)
    if value_type == "number":
        return _is_number(value)
    if value_type == "color":
        return _is_color_string(value) or (
            isinstance(value, (list, tuple))
            and len(value) in (3, 4)
            and all(_is_number(channel) for channel in value)
        )
    if value_type == "color_map":
        return isinstance(value, Mapping) and all(
            isinstance(key, str) and _matches_type(color, "color")
            for key, color in value.items()
        )
    if value_type in ("number_array", "integer_array", "string_array"):
        item_type = value_type.removesuffix("_array")
        return isinstance(value, (list, tuple)) and all(
            _matches_type(item, item_type) for item in value
        )
    return False


def _validate_value(name: str, value: Any, field_spec: Mapping[str, Any]) -> None:
    value_type = str(field_spec["type"])
    if not _matches_type(value, value_type):
        raise ValueError(f"Blueprint field {name!r} must be {value_type}")
    if "enum" in field_spec and value not in field_spec["enum"]:
        raise ValueError(f"Blueprint field {name!r} must be one of {field_spec['enum']}")
    if "items_enum" in field_spec and any(item not in field_spec["items_enum"] for item in value):
        raise ValueError(f"Blueprint field {name!r} contains an unsupported item")
    if _is_number(value):
        minimum = field_spec.get("minimum")
        maximum = field_spec.get("maximum")
        if minimum is not None and value < minimum:
            raise ValueError(f"Blueprint field {name!r} must be >= {minimum}")
        if maximum is not None and value > maximum:
            raise ValueError(f"Blueprint field {name!r} must be <= {maximum}")
    length = field_spec.get("length")
    if length is not None and len(value) != int(length):
        raise ValueError(f"Blueprint field {name!r} must contain {length} items")
    if field_spec.get("pose_array"):
        if any(abs(float(v)) > 100000 for v in value):
            raise ValueError(f"Blueprint field {name!r} exceeds pose numeric bounds")
        for offset in range(0, len(value), 7):
            if sum(float(v) ** 2 for v in value[offset + 3:offset + 7]) < 1e-12:
                raise ValueError(f"Blueprint field {name!r} has a zero quaternion")
    max_length = field_spec.get("max_length")
    if max_length is not None and len(value) > int(max_length):
        raise ValueError(f"Blueprint field {name!r} must contain at most {max_length} items")


def _binding_value_contract(field_spec: Mapping[str, Any]) -> dict[str, Any]:
    return {
        key: value
        for key, value in field_spec.items()
        if key not in ("required", "semantics")
    }


def _menu_contracts(component):
    primitive = PRIMITIVES[component.type]
    if primitive["host"] != "system_menu":
        return
    properties = {name: field["default"] for name, field in primitive["properties"].items() if "default" in field}
    properties.update(component.properties)
    bindings = component.bindings
    for event in primitive["events"]:
        secondary = event == "secondary_action"
        action = properties.get("secondary_action" if secondary else "action", "")
        if not action:
            continue
        kind = _menu_kind(primitive, event)
        contract = dict(
            action=action, title=properties.get("title", ""), kind=kind,
            off=properties["secondary_text"] if secondary else properties.get("locked_text"),
            on=properties["secondary_text"] if secondary else properties.get("unlocked_text"),
            unavailable=properties["secondary_text"] if secondary else properties.get("unavailable_text"),
            value_binding="" if secondary else bindings.get("value", ""),
            available_binding=bindings.get("secondary_available" if secondary else "available", ""),
            available_default=not secondary, visible_binding=bindings.get("visible", ""),
            visible_default=properties["visible"], detail_binding=bindings.get("detail", ""),
            options_binding=bindings.get("options", ""), empty=properties.get("empty_text"),
            dialog_title=properties.get("dialog_title"), confirm=properties.get("confirm_text"),
            cancel=properties.get("cancel_text"), user_overridable=component.user_overridable,
        )
        if kind == "text":
            # Free-text rows open an editor; they never merge with toggles.
            contract.update(placeholder=properties["placeholder"],
                max_length=properties["max_length"], submit_text=properties["submit_text"])
        yield properties.get("secondary_item_key" if secondary else "item_key", ""), contract


def _menu_kind(primitive: Mapping[str, Any], event: str) -> str:
    """toggle (boolean event), select (bound options) or text (free string)."""
    if primitive["implementation"] == "menu_action":
        return "action"
    if "options" in primitive["bindings"]:
        return "select"
    return "text" if primitive["events"][event]["value_type"] == "string" else "toggle"


def _menu_row_extras(
    properties: dict[str, Any], bindings: dict[str, str], *, order: int | None,
    **optional_bindings: str | None,
) -> None:
    """Add the optional system-menu ``order`` property and row bindings.

    ``order`` is only written when given so existing declarations serialize
    exactly as before.
    """
    if order is not None:
        properties["order"] = order
    for name, binding in optional_bindings.items():
        if binding:
            bindings[name] = binding


def _required_wire_integer(name: str, value: Any, *, positive: bool) -> int:
    if not isinstance(value, int) or isinstance(value, bool):
        raise ValueError(f"Blueprint {name} must be an integer")
    parsed = int(value)
    if parsed > int(LIMITS["wire_integer_max"]):
        raise ValueError(
            f"Blueprint {name} must be <= {LIMITS['wire_integer_max']}"
        )
    if parsed < (1 if positive else 0):
        qualifier = "greater than zero" if positive else "non-negative"
        raise ValueError(f"Blueprint {name} must be {qualifier}")
    return parsed


@dataclass(frozen=True)
class BlueprintTransform:
    position: tuple[float, float, float] = field(default_factory=_default_position)
    rotation: tuple[float, float, float, float] = field(default_factory=_default_rotation)
    scale: tuple[float, float, float] = field(default_factory=_default_scale)

    def __post_init__(self) -> None:
        if len(self.position) != 3 or len(self.rotation) != 4 or len(self.scale) != 3:
            raise ValueError("Blueprint transform has invalid dimensions")
        values = (*self.position, *self.rotation, *self.scale)
        if any(not _is_number(value) for value in values):
            raise ValueError("Blueprint transform must contain numbers")
        if any(not math.isfinite(float(value)) for value in values):
            raise ValueError("Blueprint transform must contain finite values")
        if any(float(value) <= 0.0 for value in self.scale):
            raise ValueError("Blueprint transform scale must be positive")
        if sum(float(value) ** 2 for value in self.rotation) <= 1e-12:
            raise ValueError("Blueprint transform rotation must be non-zero")

    def to_dict(self) -> dict[str, Any]:
        return {
            "position": list(self.position),
            "rotation": list(self.rotation),
            "scale": list(self.scale),
        }


@dataclass(frozen=True)
class BlueprintComponent:
    id: str
    type: str
    anchor: str | None = None
    transform: BlueprintTransform = field(default_factory=BlueprintTransform)
    properties: Mapping[str, Any] = field(default_factory=lambda: _mapping(None))
    bindings: Mapping[str, str] = field(default_factory=lambda: _mapping(None))
    user_overridable: bool | None = None

    def __post_init__(self) -> None:
        if not isinstance(self.id, str) or not self.id.strip():
            raise ValueError("Blueprint component id must not be empty")
        if not isinstance(self.type, str) or self.type not in SUPPORTED_PRIMITIVES:
            raise ValueError(f"unsupported Blueprint component type {self.type!r}")
        primitive = PRIMITIVES[self.type]
        anchor = self.anchor
        if anchor is None:
            anchor = str(primitive["default_anchor"])
            object.__setattr__(self, "anchor", anchor)
        if anchor not in primitive["anchors"]:
            raise ValueError(f"unsupported Blueprint anchor {anchor!r}")
        user_overridable = self.user_overridable
        if user_overridable is None:
            user_overridable = bool(primitive["user_visibility_override"])
            object.__setattr__(self, "user_overridable", user_overridable)
        if not isinstance(user_overridable, bool):
            raise ValueError("Blueprint user_overridable must be boolean")
        if user_overridable and not bool(primitive["user_visibility_override"]):
            raise ValueError(
                f"{self.type} does not support headset visibility overrides"
            )
        object.__setattr__(self, "properties", _mapping(self.properties))
        object.__setattr__(self, "bindings", _mapping(self.bindings))
        if any(not isinstance(key, str) or not key.strip() for key in self.properties):
            raise ValueError("Blueprint property names must be non-empty strings")
        if any(
            not isinstance(key, str)
            or not key.strip()
            or not isinstance(value, str)
            or not value.strip()
            for key, value in self.bindings.items()
        ):
            raise ValueError("Blueprint bindings must use non-empty property and state keys")
        property_specs = primitive["properties"]
        binding_specs = primitive["bindings"]
        unknown_properties = set(self.properties) - set(property_specs)
        unknown_bindings = set(self.bindings) - set(binding_specs)
        if unknown_properties:
            raise ValueError(
                f"unsupported {self.type} properties: {', '.join(sorted(unknown_properties))}"
            )
        if unknown_bindings:
            raise ValueError(
                f"unsupported {self.type} bindings: {', '.join(sorted(unknown_bindings))}"
            )
        for name, field_spec in property_specs.items():
            if field_spec.get("required") and name not in self.properties:
                raise ValueError(f"{self.type} property {name!r} is required")
        for name, value in self.properties.items():
            _validate_value(name, value, property_specs[name])
        for name, field_spec in binding_specs.items():
            if field_spec.get("required") and name not in self.bindings:
                raise ValueError(f"{self.type} binding {name!r} is required")
        groups = primitive.get("binding_groups", {})
        complete_groups = 0
        for group_name, members in groups.items():
            present = [member in self.bindings for member in members]
            if any(present) and not all(present):
                raise ValueError(f"{self.type} binding group {group_name!r} must be complete")
            complete_groups += int(all(present))
        if (
            primitive.get("constraints", {}).get("at_least_one_complete_binding_group")
            and complete_groups == 0
        ):
            raise ValueError(f"{self.type} requires at least one complete binding group")

    def to_dict(self) -> dict[str, Any]:
        return {
            "id": self.id,
            "type": self.type,
            "anchor": self.anchor,
            "transform": self.transform.to_dict(),
            "properties": dict(self.properties),
            "bindings": dict(self.bindings),
            "user_overridable": self.user_overridable,
        }

    @classmethod
    def ground_grid(
        cls, id: str = "ground", *, placement_target: str = "",
        visible_binding: str | None = None,
        transform: BlueprintTransform | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Transparent XZ floor grid; dimensions/spacing/line width are metres.

        ``placement_target`` shares a robot component's local recenter offset,
        not its animated base pose. Set the grid's transform to the desired
        ground origin; it stays stationary as the robot walks or jumps.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("placement_target", placement_target)
        return cls(id=id, type="ground_grid", transform=transform or BlueprintTransform(),
                   properties=component_properties,
                   bindings={"visible": visible_binding} if visible_binding else {},
                   user_overridable=user_overridable)

    @classmethod
    def model_lighting(
        cls, id: str = "lighting", *, visible_binding: str | None = None,
        key_energy_binding: str | None = None, fill_energy_binding: str | None = None,
        transform: BlueprintTransform | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """One shadow-free key/fill rig per Blueprint, lighting robot_model only.

        Configure key/fill energy and colors in properties. The transform's
        rotation rotates both light directions; position has no effect.
        """
        bindings = {key: value for key, value in dict(visible=visible_binding,
                    key_energy=key_energy_binding, fill_energy=fill_energy_binding).items() if value}
        return cls(id=id, type="model_lighting", transform=transform or BlueprintTransform(),
                   properties=dict(properties or {}), bindings=bindings,
                   user_overridable=user_overridable)

    @classmethod
    def robot_model(
        cls,
        id: str,
        *,
        asset_sha256: str,
        asset_size: int,
        asset_port: int,
        joint_names: tuple[str, ...] | list[str],
        joint_positions_binding: str,
        base_pose_binding: str,
        sample_binding: str,
        visible_binding: str | None = None,
        transform: BlueprintTransform | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Display a robot-hosted GLB; angles are radians in ``joint_names`` order.

        Assets are fetched from the connected robot at ``asset_port`` using
        ``/blueprint-assets/<asset_sha256>.glb``. No APK robot bundle is used.

        ``base_pose`` is [x, y, z, qx, qy, qz, qw] in the component's local
        XR frame (metres, Y up). Publish all three bindings together; change
        ``sample`` only for a new robot sample, not for unrelated UI updates.
        """
        component_properties = dict(properties or {})
        if not isinstance(asset_sha256, str) or not re.fullmatch(r"[0-9a-f]{64}", asset_sha256):
            raise ValueError("asset_sha256 must be a lowercase SHA-256 digest")
        component_properties.update(asset_sha256=asset_sha256, asset_size=asset_size,
                                    asset_port=asset_port, joint_names=list(joint_names))
        bindings = {
            "joint_positions": joint_positions_binding,
            "base_pose": base_pose_binding,
            "sample": sample_binding,
        }
        if visible_binding:
            bindings["visible"] = visible_binding
        return cls(
            id=id,
            type="robot_model",
            transform=transform or BlueprintTransform(),
            properties=component_properties,
            bindings=bindings,
            user_overridable=user_overridable,
        )

    @classmethod
    def audio_cue(
        cls, id: str, *, pulse_binding: str, notes_binding: str,
        enabled: bool = True, volume: float = 1.0,
        enabled_binding: str | None = None, volume_binding: str | None = None,
    ) -> "BlueprintComponent":
        """Play a host-selected short melody, independent of physical controllers.

        Require the CURRENT connected peer's blueprint_audio_cue_v1 Hello in
        stats.peer_capabilities; re-evaluate each generation/connection_generation.
        Local schema knowledge, retain_supported and spec hashes are not gates.
        The bridge strips unsupported audio_cue and its exclusive state keys,
        preserving shared keys, haptics, ghosts and other Blueprint components.

        pulse and notes are required binding declarations. In a state snapshot
        supply both or neither. pulse is an integral JSON number in
        [-9007199254740991, 9007199254740991]; bool/fraction/nonfinite are invalid.
        notes is an array of 0..4 strings from do/re/mi/fa/low, in playback order.
        [] with a changed pulse cancels. Missing both preserves the baseline
        without triggering; a single missing member or null rejects the entire
        snapshot. enabled defaults true; volume defaults 1 (finite 0..1).
        Optional bindings fall back to properties when absent; bad types/ranges
        reject atomically without consuming tokens. SDK update() merges values:
        send notes AND pulse in one update to replace a batch atomically.

        First valid pulse is a silent baseline. Same token and parameter-only
        changes never replay; jumps/decreases execute only the observed batch.
        Latest-wins transport may lose whole batches: no network exactly-once
        promise. Valid disabled/muted/hidden/suspended samples consume then drop;
        recovery never replays. enabled=false, volume=0 or lifecycle invalidation
        stops current audio even with the same token. Local Display settings'
        Mute host audio cues persists and cannot be overridden by the host.

        One global non-overlapping channel per runtime, at most four notes.
        Last eligible changed instance in Blueprint array order replaces the
        channel, including an empty batch; no backlog. Disabled instances cancel
        only their own active batch. One synthesized PCM buffer has 80 ms notes,
        20 ms gaps: four notes = 380 ms (do 523.25, re 587.33, mi 659.25,
        fa 698.46, low 261.63 Hz), 5 ms fades and -12 dB peak before volume.
        Planned batch onset is local snapshot acceptance (t_accept); if the
        start check now-t_accept is >40 ms before/after synthesis, drop the batch.
        Exactly 40 ms is eligible. Once started at t_start, note i has PCM onset
        t_start+i*100 ms, i=0..3. At each process callback, mixer lateness is
        (now-t_start)-floor(playback_position_seconds*1000); >40 ms drops all
        remaining audio, exactly 40 ms alone does not. There is no per-note timer,
        compression of gaps or catch-up. Playback also stops when elapsed is
        greater than PCM duration+40 ms, at the next observable process callback.
        Cancel/replace stops the old player first; replacement overwrites its
        stream and t_start/deadline. No callback or queued old sequence can
        restart it or stop the replacement at an old deadline.
        These are local software scheduling checks, not measured speaker/DAC
        latency or hard deadlines during a blocked callback. Already mixed device
        output cannot be recalled; no host clock age inference is made.

        Every accepted Blueprint, even identical ID/revision, clear/removal/
        recreation/disconnect/host/session/connection generation resets current
        audio and silent baselines. Background/pause/focus loss cancels promptly.
        Sound requires a focused OpenXR session and valid tracked head, but no
        physical controller. Head tracking loss/recenter cancels current audio.
        Only observed invalidation can cancel: an unreceived robot exit/loss
        cannot be inferred. Robot matching, tolerances, point counts, the 0.5 s
        hold and resume decision stay host-owned; APK only plays. Use one batch
        for rapid 1-to-4 progress, alongside independent left/right haptics.
        Perceived clarity, device output latency and lifecycle behavior require
        wearer acceptance on target hardware.
        """
        bindings = {"pulse": pulse_binding, "notes": notes_binding}
        bindings.update({key: value for key, value in dict(
            enabled=enabled_binding, volume=volume_binding,
        ).items() if value is not None})
        return cls(id=id, type="audio_cue", properties=dict(
            enabled=enabled, volume=volume,
        ), bindings=bindings)

    @classmethod
    def controller_haptic(
        cls, id: str, *, side: str, pulse_binding: str,
        amplitude: float = 0.5, duration_ms: float = 50, enabled: bool = True,
        amplitude_binding: str | None = None, duration_ms_binding: str | None = None,
        enabled_binding: str | None = None,
    ) -> "BlueprintComponent":
        """Trigger physical controller feedback from host state, without geometry.

        World Node3D, multiple instances; side is left/right. pulse is a required
        refresh_token binding: integral JSON number in [-9007199254740991,
        9007199254740991] (2**53-1, exactly representable through JSON/Godot).
        Booleans, fractions, nonfinite and out-of-range values are rejected.
        The first valid value only establishes a baseline. Each observed change
        emits once, including decreases; equal values and skipped numbers never
        replay. Send a baseline state before changing the token.

        amplitude defaults to .5 (0..1); duration_ms to 50 (10..1000); enabled
        to true. Optional bindings override these properties using the same
        accepted snapshot as pulse. Parameter-only changes never vibrate.
        Invalid snapshots are rejected atomically without changing the baseline.
        An omitted pulse does not reset it. Disabled, hidden, suspended,
        untracked, unbound or hand-tracking samples consume tokens silently;
        enabling/tracking recovery never replays them.

        Pulses call Haptics.pulse with milliseconds converted to seconds and
        delay zero. A new same-side pulse replaces the current OpenXR output;
        no timers, event queue or catch-up. Components run in Blueprint array
        order, so the last eligible changed instance on a side wins that state.
        Left and right are independent. Local UI haptics keep their behavior.

        Every accepted Blueprint, including an identical ID/revision resend,
        rebuilds instances and baselines: its first valid state is silent.
        Clear/removal/recreation/disconnect/host or connection generation change
        also rebuilds; no old tokens are replayed. No periodic effects survive.
        A currently submitted hardware pulse may finish within duration_ms.

        Gate on the real connected peer's blueprint_controller_haptic_v1 Hello
        capability (XrSession.stats().peer_capabilities), never retain_supported
        or spec hash. The bridge strips components whose primitive declares a
        ``peer_capability`` the connected headset did not advertise, together
        with their exclusive state keys, preserving shared keys and other
        components. Unknown components are ignored by consumers;
        keep other Blueprint components and legacy pause-ghost lines active.
        Robot matching, resume, deadman and safety remain host-owned.
        """
        bindings = {"pulse": pulse_binding}
        bindings.update({key: value for key, value in dict(
            amplitude=amplitude_binding, duration_ms=duration_ms_binding,
            enabled=enabled_binding,
        ).items() if value is not None})
        return cls(id=id, type="controller_haptic", properties=dict(
            side=side, amplitude=amplitude, duration_ms=duration_ms, enabled=enabled,
        ), bindings=bindings)

    @classmethod
    def controller_model(
        cls, id: str, *, side: str, pose_binding: str,
        model: str = "auto", opacity: float = 0.4, smoothing_ms: float = 40,
        profile_binding: str | None = None, color_binding: str | None = None,
        visible_binding: str | None = None,
        transform: BlueprintTransform | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Offline translucent controller ghost at a historical xr_state pose.

        World anchor only; same-side multiple instances are independent.
        side is left/right. model IDs: auto, pico_4, pico_4_ultra, quest_2,
        quest_3, quest_3s, quest_pro, generic. Explicit model wins; auto uses
        nonempty bound profile first, then that side's runtime profile, then
        generic. Bind the full OpenXR profile captured with the pause pose,
        never a WebXR asset ID. Shared profiles cannot identify every hardware
        generation; specify model when known. Explicit/runtime mismatches keep
        the requested mesh and report approximate registration.

        pose is exactly [x,y,z,qx,qy,qz,qw], metres and the same action/space
        as xr_state.controllers[side].pose, not the UI ray. The APK applies
        inverse(reported_runtime) * grip_runtime from valid same-tick poses.
        No host grip conversion/offset is needed. A captured relation is frozen
        per instance/profile/space/session. Without it the mesh is placed at
        the reported pose and marked approximate, never following live hands.

        Color defaults to white and multiplies texture RGB. Final alpha is
        texture alpha * material alpha * color alpha * opacity.
        opacity is 0..1 (default .4). No shadows, depth writes, collisions or
        input interception; actual visual occlusion/alignment needs device QA.
        smoothing_ms is 0..1000 (default 40): render-frame exponential position
        interpolation and shortest-arc slerp. Zero and the first sample snap.

        A valid static target persists without sample tokens or stale expiry,
        including tracking loss. Bad arrays/nonfinite/zero quaternions do not
        replace valid targets. Hiding/suspension preserves the instance target;
        replacement/clear/disconnect destroys it. Space changes invalidate
        targets until a new Blueprint revision/snapshot. Component transform
        left-multiplies the bound world pose; identity reproduces xr_state
        without applying XROrigin twice.

        New SDK support does not imply old APK support. Use the dedicated
        blueprint_pause_ghost_v1 capability or explicit lines/models mode
        with a verified installed APK. Retain legacy lines for old APKs.
        Render-only: matching, safety and resume remain host-owned.
        """
        if side not in ("left", "right"):
            raise ValueError("side must be left or right")
        if model not in ("auto", "pico_4", "pico_4_ultra", "quest_2",
                          "quest_3", "quest_3s", "quest_pro", "generic"):
            raise ValueError("unsupported controller model")
        props = dict(properties or {})
        props.update(side=side, model=model, opacity=opacity, smoothing_ms=smoothing_ms)
        bindings = {"pose": pose_binding}
        bindings.update({key: value for key, value in dict(
            profile=profile_binding, color=color_binding, visible=visible_binding
        ).items() if value})
        return cls(id=id, type="controller_model",
                   transform=transform or BlueprintTransform(), properties=props,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def hand_model(
        cls, id: str, *, side: str, joints_binding: str,
        opacity: float = 0.4, smoothing_ms: float = 40,
        color_binding: str | None = None, visible_binding: str | None = None,
        transform: BlueprintTransform | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Offline skinned hand ghost driven only by this instance's history.

        World anchor only; left/right and same-side instances are independent.
        joints is exactly 182 numbers: 26 spatial poses [x,y,z,qx,qy,qz,qw],
        in xr_state.hands tracking space, metres. OpenXR order: palm=0,
        wrist=1; thumb metacarpal/proximal/distal/tip=2..5; index metacarpal/
        proximal/intermediate/distal/tip=6..10; middle=11..15; ring=16..20;
        little=21..25. These are spatial poses, never parent-local rotations.
        The APK converts to skeleton parent-local poses with imported inverse
        binds and handedness mapping. It never modifies the live tracker or
        uses a live XRHandModifier3D to drive historical instances.

        No validity mask: capture only all 26 valid positions AND orientations.
        Never zero-pad lost joints. Keep the historical snapshot through
        subsequent live tracking loss. Until a complete snapshot exists,
        publish visible=false and omit joints.

        Color defaults to white and multiplies texture RGB; final alpha is
        texture alpha * material alpha * color alpha * opacity.
        opacity is 0..1, default .4. No shadows, depth writes, collisions or
        input interception. smoothing_ms is 0..1000, default 40: render-frame
        exponential position interpolation/shortest-arc slerp; zero and the
        first sample snap. Static targets have no sample/stale expiry.
        Bad lengths/nonfinite/zero quaternions retain valid targets.

        Component transform left-multiplies each spatial joint pose; the APK
        maps tracking space to scene world once, with identity preserving the
        xr_state.hands space. Space/origin changes invalidate targets until a
        new Blueprint revision/snapshot. Hiding/suspension preserves targets;
        replacement/clear/disconnect destroys them.
        Use blueprint_pause_ghost_v1 or verified explicit models/lines mode,
        not local retain_supported, to select legacy lines on old APKs.
        Matching, safety and resume remain host-owned.
        """
        if side not in ("left", "right"):
            raise ValueError("side must be left or right")
        props = dict(properties or {})
        props.update(side=side, opacity=opacity, smoothing_ms=smoothing_ms)
        bindings = {"joints": joints_binding}
        bindings.update({key: value for key, value in dict(
            color=color_binding, visible=visible_binding
        ).items() if value})
        return cls(id=id, type="hand_model",
                   transform=transform or BlueprintTransform(), properties=props,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def label(
        cls,
        id: str,
        *,
        text: str = _LABEL_DEFAULT_TEXT,
        anchor: str = _LABEL_DEFAULT_ANCHOR,
        transform: BlueprintTransform | None = None,
        text_binding: str | None = None,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Billboard text attached to the world, head, a controller or a palm.

        ``text`` is the static fallback; a bound ``text`` or ``color`` state
        value replaces it at runtime. ``pixel_size`` is metres per font pixel.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("text", text)
        bindings: dict[str, str] = {}
        if text_binding:
            bindings["text"] = text_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        return cls(
            id=id,
            type="label",
            anchor=anchor,
            transform=transform or BlueprintTransform(),
            properties=component_properties,
            bindings=bindings,
            user_overridable=user_overridable,
        )

    @classmethod
    def status_lamp(
        cls,
        id: str,
        *,
        text: str = _STATUS_LAMP_DEFAULT_TEXT,
        anchor: str = _STATUS_LAMP_DEFAULT_ANCHOR,
        transform: BlueprintTransform | None = None,
        state_binding: str,
        text_binding: str | None = None,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Coloured status dot with an optional caption, e.g. on a controller.

        The bound ``state`` string selects a colour: ``active``, ``warning``,
        ``error`` and ``inactive`` have built-in colours, ``colors`` maps any
        state to a custom colour, and states in ``pulse_states`` blink at
        ``pulse_hz``. ``radius`` is in metres.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("text", text)
        bindings = {"state": state_binding}
        if text_binding:
            bindings["text"] = text_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        return cls(
            id=id,
            type="status_lamp",
            anchor=anchor,
            transform=transform or BlueprintTransform(),
            properties=component_properties,
            bindings=bindings,
            user_overridable=user_overridable,
        )

    @classmethod
    def path(
        cls,
        id: str,
        *,
        points: tuple[float, ...] | list[float] = (),
        points_binding: str | None = None,
        color_binding: str | None = None,
        visible_binding: str | None = None,
        transform: BlueprintTransform | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Polyline such as a planned route drawn on the ground.

        ``points`` and the bound ``points`` state value are flat
        ``[x0, y0, z0, x1, y1, z1, ...]`` lists of at most 2048 points in the
        component's local XR frame (metres, Y up). ``width`` is in metres.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("points", list(points))
        bindings = {key: value for key, value in dict(visible=visible_binding,
                    points=points_binding, color=color_binding).items() if value}
        component = cls(id=id, type="path", transform=transform or BlueprintTransform(),
                        properties=component_properties, bindings=bindings,
                        user_overridable=user_overridable)
        if len(component.properties["points"]) % 3:
            raise ValueError("path points must be a flat list of x, y, z triples")
        return component

    @classmethod
    def marker(
        cls,
        id: str,
        *,
        shape: str = _MARKER_DEFAULT_SHAPE,
        text: str = _MARKER_DEFAULT_TEXT,
        anchor: str = _MARKER_DEFAULT_ANCHOR,
        transform: BlueprintTransform | None = None,
        position_binding: str | None = None,
        color_binding: str | None = None,
        text_binding: str | None = None,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Goal or waypoint marker: ``sphere``, ``ring``, ``arrow`` or ``pin``.

        ``size`` is the marker extent in metres. The bound ``position`` is an
        ``[x, y, z]`` offset in the component's local frame. An ``arrow``
        starts at that point and points along the component's local -Z.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("shape", shape)
        component_properties.setdefault("text", text)
        if component_properties["shape"] not in _MARKER_SHAPES:
            raise ValueError(f"marker shape must be one of {', '.join(_MARKER_SHAPES)}")
        bindings = {key: value for key, value in dict(visible=visible_binding,
                    position=position_binding, color=color_binding,
                    text=text_binding).items() if value}
        return cls(id=id, type="marker", anchor=anchor,
                   transform=transform or BlueprintTransform(),
                   properties=component_properties, bindings=bindings,
                   user_overridable=user_overridable)

    @classmethod
    def menu_item(
        cls, id: str, *, title: str, action: str, value_binding: str,
        available_binding: str | None = None, visible_binding: str | None = None,
        item_key: str = "", locked_text: str = "Enable", unlocked_text: str = "Disable",
        unavailable_text: str = "Unavailable", user_overridable: bool | None = None,
        properties: Mapping[str, Any] | None = None,
        text_binding: str | None = None, title_binding: str | None = None,
        detail_binding: str | None = None, order: int | None = None,
        ack_sequence_binding: str | None = None, ack_result_binding: str | None = None,
        ack_text_binding: str | None = None,
    ) -> "BlueprintComponent":
        """Contribute one on/off row to the system-owned hand/controller menu.

        The row shows ``title`` and ``locked_text`` / ``unlocked_text`` for the
        bound boolean ``value``; selecting it emits ``action`` with the toggled
        value (a boolean). The headset never changes ``value`` itself.

        Optional item_key explicitly merges identical declarations in this
        Blueprint. The first declaration owns the emitted event identity.

        Optional text bindings: a bound ``text`` replaces the locked/unlocked
        status text (``unavailable_text`` still applies when unavailable),
        ``title`` replaces the static title, and ``detail`` adds a small
        second line. ``order`` (-100..100, default 0) sorts robot rows by
        ``(order, declaration order)``. The ``ack_*`` bindings show the host's
        result for this row's own event; the rule is described on
        ``menu_action``. Headsets without these optional fields drop them and
        show the static text without acknowledgement feedback.
        """
        bindings = {"value": value_binding}
        if available_binding:
            bindings["available"] = available_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        component_properties = dict(properties or {})
        component_properties.update(title=title, action=action,
            item_key=item_key, locked_text=locked_text, unlocked_text=unlocked_text,
            unavailable_text=unavailable_text)
        _menu_row_extras(component_properties, bindings, order=order,
            text=text_binding, title=title_binding, detail=detail_binding,
            ack_sequence=ack_sequence_binding, ack_result=ack_result_binding,
            ack_text=ack_text_binding)
        return cls(id=id, type="menu_item", properties=component_properties,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def text_input(
        cls, id: str, *, title: str, action: str, value_binding: str,
        available_binding: str | None = None, visible_binding: str | None = None,
        item_key: str = "", placeholder: str = "", max_length: int = 200,
        submit_text: str = "Send", user_overridable: bool | None = None,
        properties: Mapping[str, Any] | None = None,
    ) -> "BlueprintComponent":
        """Contribute a free-text prompt row to the system-owned menu.

        Selecting the row opens an in-headset editor with a virtual keyboard.
        Submitting emits ``action`` with the entered text as a string value.
        The headset drops empty submissions and caps input at ``max_length``
        characters; the host should still trim and validate the text, then
        echo the accepted text through ``value_binding`` (the row shows it, or
        ``placeholder`` while it is empty).

        Gate on the connected peer's ``blueprint_text_input_v1`` Hello
        capability (``XrSession.stats().peer_capabilities``). The bridge strips
        text_input rows and their exclusive state keys per connection when that
        capability is absent, so older headsets keep the rest of the Blueprint.
        """
        bindings = {"value": value_binding}
        if available_binding:
            bindings["available"] = available_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        component_properties = dict(properties or {})
        component_properties.update(title=title, action=action, item_key=item_key,
            placeholder=placeholder, max_length=max_length, submit_text=submit_text)
        return cls(id=id, type="text_input", properties=component_properties,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def choice_dialog(
        cls, id: str, *, action: str, request_id_binding: str,
        visible_binding: str, available_binding: str,
        acknowledged_request_binding: str, message_binding: str,
        text_binding: str, choices: list[str], button_labels: list[str],
        title: str = "Choose a result",
    ) -> "BlueprintComponent":
        """Automatically show up to three immediate-choice buttons in front of the wearer.

        No choice is preselected and there is no dismiss action. The action
        value is a JSON string with request_id, choice and a unique attempt.
        The host validates identity and choice, then echoes the exact string
        through acknowledged_request_binding on failure to enable retry, or
        hides the dialog after committing. Buttons disable locally on press.
        After ten seconds without acknowledgement they offer retry with a
        timeout message. A changed request, hidden/suspended dialog or changed
        availability cancels held pointer input. Older headsets omit this
        unknown primitive.
        """
        return cls(id=id, type="choice_dialog", anchor="head", user_overridable=False,
            properties={"action": action, "title": title, "choices": list(choices),
                        "button_labels": list(button_labels)},
            bindings={"visible": visible_binding, "available": available_binding,
                      "request_id": request_id_binding, "text": text_binding,
                      "acknowledged_request": acknowledged_request_binding, "message": message_binding})

    @classmethod
    def menu_action(
        cls, id: str, *, action: str, text: str = "", detail: str = "",
        unavailable_text: str = "", style: str = "normal", order: int = 0,
        item_key: str = "",
        text_binding: str | None = None, detail_binding: str | None = None,
        available_binding: str | None = None, visible_binding: str | None = None,
        highlight_binding: str | None = None, intent_binding: str | None = None,
        ack_sequence_binding: str | None = None, ack_result_binding: str | None = None,
        ack_text_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
    ) -> "BlueprintComponent":
        """Momentary button row in the system-owned hand/controller menu.

        Use it for actions without an on/off value: STOP, start/stop
        recording, mark success/failure, switch mode. The row appears in both
        the bare-hand palm menu (right index finger poke) and the controller
        menu (Menu button + right ray). ``text`` / ``detail`` are the static
        main and second-line texts; bound ``text`` / ``detail`` replace them.
        ``available`` (default true) greys the row out and blocks presses;
        ``unavailable_text`` then replaces the main text when non-empty.
        ``highlight`` draws an emphasized (breathing outline) state, e.g.
        "recording". Not hideable from headset settings.

        ``style`` is ``normal``, ``primary`` (blue) or ``danger`` (red). The
        first visible ``danger`` row is pinned full-width at the top of the
        robot section at a fixed position, so a STOP button never moves; other
        rows are sorted by ``(order, declaration order)`` (``order``
        -100..100) in a two-column grid. Keep to one danger row and at most
        six other rows to avoid paging.

        Each press emits one ``BlueprintEvent`` with ``action`` and ``value`` =
        the ``intent`` string the headset was showing at press time (``""``
        when unbound). A controller trigger pins that row's intent and value
        when pressed; releasing it never adopts a host update received while
        it was held. A changed intent is rejected locally. The host must check
        the event against its current state and
        reject a stale intent instead of performing the opposite action
        (e.g. bind ``intent="enter_teleop"`` while the text reads "Stand ->
        Teleop"). A STOP handler may ignore the intent and always stop. The
        headset keeps no value, never repeats a press during one contact, and
        sends nothing while the row is unavailable, hidden, just re-laid-out,
        suspended or after a reconnect. ``event.timestamp_ns`` is headset
        ``godot_ticks_ns``, the same clock domain as ``XrFrame.timestamp_ns``,
        so recordings can be trimmed at the exact press.

        Acknowledgement (all ``system_menu`` rows): bind ``ack_sequence``
        (integer), ``ack_result`` (``accepted``, ``rejected``, ``deferred`` or
        ``""``) and optionally ``ack_text``. A row shows feedback only when
        ``ack_sequence`` equals the ``BlueprintEvent.sequence`` that row last
        emitted, so many rows may share one set of keys; the recommended keys
        are ``ui.ack.sequence``, ``ui.ack.result`` and ``ui.ack.text``.
        Publish the acknowledgement in the same ``blueprint.update`` snapshot
        that applies the resulting state change. ``deferred`` means the action
        was taken over by a longer flow such as a ``countdown``. A row with
        ``ack_sequence`` bound shows "no response" if no matching
        acknowledgement arrives within about 2 s; disconnect, Blueprint
        replacement and suspension clear pending acknowledgements.

        Peer gating: only headsets advertising ``blueprint_hand_ops_v1``
        receive this component; the bridge strips it (and state keys only it
        uses) for older headsets. Check
        ``BLUEPRINT_HAND_OPS_CAPABILITY in XrSession.stats().peer_capabilities``
        before relying on it. ``Blueprint`` validation and the Rust
        ``Blueprint::retain_supported`` only reflect this SDK's local spec and
        say nothing about the connected headset. Never rely on a bare-hand STOP
        button on an old APK; keep the physical e-stop and controller paths.
        """
        if style not in _MENU_ACTION_STYLES:
            raise ValueError(f"menu_action style must be one of {', '.join(_MENU_ACTION_STYLES)}")
        component_properties = dict(properties or {})
        component_properties.update(action=action, text=text, detail=detail,
            unavailable_text=unavailable_text, style=style, item_key=item_key)
        bindings: dict[str, str] = {}
        _menu_row_extras(component_properties, bindings, order=order,
            text=text_binding, detail=detail_binding, available=available_binding,
            visible=visible_binding, highlight=highlight_binding, intent=intent_binding,
            ack_sequence=ack_sequence_binding, ack_result=ack_result_binding,
            ack_text=ack_text_binding)
        return cls(id=id, type="menu_action", properties=component_properties,
                   bindings=bindings)

    @classmethod
    def menu_select(
        cls, id: str, *, title: str, action: str, options_binding: str, value_binding: str,
        available_binding: str | None = None, visible_binding: str | None = None,
        item_key: str = "", dialog_title: str = "", confirm_text: str = "Confirm",
        cancel_text: str = "Cancel", empty_text: str = "Not set",
        unavailable_text: str = "Unavailable", user_overridable: bool | None = None,
        properties: Mapping[str, Any] | None = None,
        title_binding: str | None = None, detail_binding: str | None = None,
        order: int | None = None, ack_sequence_binding: str | None = None,
        ack_result_binding: str | None = None, ack_text_binding: str | None = None,
    ) -> "BlueprintComponent":
        """Contribute a choose-one row to the system-owned hand/controller menu.

        The row shows ``title`` and the bound ``value`` (``empty_text`` when it
        is ``""``). Clicking it opens a dialog in front of the wearer listing
        the bound ``options`` (a string array), with the current value
        preselected, titled ``dialog_title`` (``title`` when empty). Confirm
        emits ``action`` with the chosen option string, even when it equals
        the current value; Cancel, disconnect, a Blueprint replacement or
        ``available`` turning false closes the dialog without an event. The
        headset never changes ``value`` itself: publish the accepted choice.
        Empty strings in ``options`` are selectable and emit ``""``. If a
        state update changes the options or selected choice during a pointer
        press, that press is cancelled; press again to confirm the new choice.

        Optional: bound ``title`` replaces the static title, ``detail`` adds a
        small second line, ``order`` (-100..100) sorts robot rows, and the
        ``ack_*`` bindings acknowledge the confirmed choice's event sequence
        (rule described on ``menu_action``).
        """
        bindings = {"options": options_binding, "value": value_binding}
        if available_binding:
            bindings["available"] = available_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        component_properties = dict(properties or {})
        component_properties.update(title=title, action=action, item_key=item_key,
            dialog_title=dialog_title, confirm_text=confirm_text, cancel_text=cancel_text,
            empty_text=empty_text, unavailable_text=unavailable_text)
        _menu_row_extras(component_properties, bindings, order=order,
            title=title_binding, detail=detail_binding,
            ack_sequence=ack_sequence_binding, ack_result=ack_result_binding,
            ack_text=ack_text_binding)
        return cls(id=id, type="menu_select", properties=component_properties,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def palm_menu(
        cls,
        id: str,
        *,
        title: str,
        action: str,
        value_binding: str,
        anchor: str = _PALM_MENU_DEFAULT_ANCHOR,
        available_binding: str | None = None,
        visible_binding: str | None = None,
        locked_text: str = _PALM_MENU_LOCKED_TEXT,
        unlocked_text: str = _PALM_MENU_UNLOCKED_TEXT,
        unavailable_text: str = _PALM_MENU_UNAVAILABLE_TEXT,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
        text_binding: str | None = None, title_binding: str | None = None,
        detail_binding: str | None = None, order: int | None = None,
        ack_sequence_binding: str | None = None, ack_result_binding: str | None = None,
        ack_text_binding: str | None = None,
    ) -> "BlueprintComponent":
        """Compatibility declaration; contributes one row to the system menu.

        Equivalent to ``menu_item``: the legacy palm anchor no longer positions
        a panel. Selecting the row emits ``action`` with the toggled value.
        The optional ``text`` / ``title`` / ``detail`` bindings, ``order`` and
        ``ack_*`` bindings behave as on ``menu_item``.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("title", title)
        component_properties.setdefault("action", action)
        component_properties.setdefault("locked_text", locked_text)
        component_properties.setdefault("unlocked_text", unlocked_text)
        component_properties.setdefault("unavailable_text", unavailable_text)
        bindings = {"value": value_binding}
        if available_binding:
            bindings["available"] = available_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        _menu_row_extras(component_properties, bindings, order=order,
            text=text_binding, title=title_binding, detail=detail_binding,
            ack_sequence=ack_sequence_binding, ack_result=ack_result_binding,
            ack_text=ack_text_binding)
        return cls(
            id=id,
            type="palm_menu",
            anchor=anchor,
            properties=component_properties,
            bindings=bindings,
            user_overridable=user_overridable,
        )

    @classmethod
    def controller_menu(
        cls,
        id: str,
        *,
        title: str,
        action: str,
        value_binding: str,
        available_binding: str | None = None,
        visible_binding: str | None = None,
        locked_text: str = _PALM_MENU_LOCKED_TEXT,
        unlocked_text: str = _PALM_MENU_UNLOCKED_TEXT,
        unavailable_text: str = _PALM_MENU_UNAVAILABLE_TEXT,
        secondary_action: str = "",
        secondary_text: str = "",
        secondary_available_binding: str | None = None,
        detail_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
        text_binding: str | None = None, title_binding: str | None = None,
        order: int | None = None, ack_sequence_binding: str | None = None,
        ack_result_binding: str | None = None, ack_text_binding: str | None = None,
    ) -> "BlueprintComponent":
        """Compatibility declaration; contributes rows to the system menu.

        ``detail`` keeps its original meaning: the detail text shown at the
        bottom of the menu. The optional ``text`` / ``title`` bindings,
        ``order`` and ``ack_*`` bindings behave as on ``menu_item``.
        """
        component_properties = dict(properties or {})
        for key, value in dict(title=title, action=action, locked_text=locked_text,
                               unlocked_text=unlocked_text, unavailable_text=unavailable_text,
                               secondary_action=secondary_action, secondary_text=secondary_text).items():
            component_properties.setdefault(key, value)
        bindings = {"value": value_binding}
        for key, binding in dict(available=available_binding, visible=visible_binding,
                                 secondary_available=secondary_available_binding, detail=detail_binding).items():
            if binding:
                bindings[key] = binding
        _menu_row_extras(component_properties, bindings, order=order,
            text=text_binding, title=title_binding,
            ack_sequence=ack_sequence_binding, ack_result=ack_result_binding,
            ack_text=ack_text_binding)
        return cls(
            id=id, type="controller_menu", properties=component_properties,
            bindings=bindings, user_overridable=user_overridable,
        )

    @classmethod
    def input_binding(
        cls, id: str, *, action: str, available_binding: str, required_binding: str,
        acknowledged_request_binding: str, success_binding: str,
        message_binding: str | None = None, target_component: str = "",
        hold_seconds: float = 1.0, ack_timeout_seconds: float = 3.0,
    ) -> "BlueprintComponent":
        """Both physical triggers held continuously -> action with a request ID.

        Echo the string event.value in acknowledged_request_binding and publish
        success atomically. Only a matching successful acknowledgement causes
        confirmation haptics. The headset owns timing and input arbitration.
        """
        bindings = dict(available=available_binding, required=required_binding,
                        acknowledged_request=acknowledged_request_binding, success=success_binding)
        if message_binding:
            bindings["message"] = message_binding
        return cls(id=id, type="input_binding", properties=dict(action=action,
            gesture="dual_trigger_hold", hold_seconds=hold_seconds,
            ack_timeout_seconds=ack_timeout_seconds, target_component=target_component),
            bindings=bindings, user_overridable=False)

    @classmethod
    def countdown(
        cls, id: str = "countdown", *, active_binding: str, remaining_ms_binding: str,
        sample_binding: str, total_ms_binding: str | None = None,
        text_binding: str | None = None, cancel_hint_binding: str | None = None,
        outcome_binding: str | None = None, outcome_text_binding: str | None = None,
        visible_binding: str | None = None, text: str = "", cancel_hint: str = "",
        stale_after_ms: float = 500, outcome_ms: float = 1200,
        properties: Mapping[str, Any] | None = None,
    ) -> "BlueprintComponent":
        """Head-locked countdown before the host starts something (singleton).

        Shows a large number (with a progress ring when ``total_ms`` is bound),
        an explanation line (``text``, e.g. "Start recording") and an optional
        ``cancel_hint`` (e.g. "Press again to cancel") in the centre of view,
        above the system menu, on top of passthrough and video. It never
        captures input. Not hideable from headset settings.

        Clock: headset and host share no clock, so the host owns the deadline
        on its own monotonic clock and, while ``active`` is true, publishes
        ``remaining_ms = max(0, deadline - now)`` together with a new
        ``sample`` token at 10 Hz or faster. The headset extrapolates from the
        time it received each new sample (``remaining_ms - (now - receipt)``),
        shows ``ceil(ms / 1000)``, and smooths small corrections. Network delay
        only makes the headset lag slightly behind. At 0 it holds until the
        host publishes ``active=false``; the headset never acts on reaching 0
        and sends no events.

        The countdown hides in the same frame when ``active`` is false (and no
        outcome is pending), no new ``sample`` arrived for ``stale_after_ms``
        (100..5000, default 500), the bindings are missing or invalid, it is
        hidden, the runtime is suspended (settings open, app paused or
        unfocused), on disconnect, or on Blueprint replacement/clear.
        Samples received while hidden or suspended are consumed without being
        displayed. Resuming requires a new sample received after resumption;
        cached samples never restart the countdown with a new receipt time.

        Outcome: when a shown countdown ends with ``active=false``, a
        non-empty ``outcome`` (``started`` green or ``cancelled`` amber) and a
        new ``sample`` in the same snapshot, the headset shows
        ``outcome_text`` (localized default when empty) for ``outcome_ms``
        (0..3000, default 1200; 0 disables it). A new ``active=true``
        replaces it immediately.

        Peer gating: only headsets advertising ``blueprint_hand_ops_v1``
        receive this component; check ``XrSession.stats().peer_capabilities``,
        not local validation or ``retain_supported``. The physical e-stop and
        any safety logic remain host-owned.
        """
        component_properties = dict(properties or {})
        component_properties.update(text=text, cancel_hint=cancel_hint,
            stale_after_ms=stale_after_ms, outcome_ms=outcome_ms)
        bindings = {"active": active_binding, "remaining_ms": remaining_ms_binding,
                    "sample": sample_binding}
        bindings.update({key: value for key, value in dict(
            total_ms=total_ms_binding, text=text_binding, cancel_hint=cancel_hint_binding,
            outcome=outcome_binding, outcome_text=outcome_text_binding,
            visible=visible_binding,
        ).items() if value})
        return cls(id=id, type="countdown", properties=component_properties,
                   bindings=bindings)

    @classmethod
    def hand_joystick(
        cls, id: str, *, side: str, active_binding: str, origin_binding: str,
        frame_binding: str, axes_binding: str, sample_binding: str,
        displacement_binding: str | None = None, dead_zone_m_binding: str | None = None,
        saturation_m_binding: str | None = None, text_binding: str | None = None,
        visible_binding: str | None = None, mode: str = "planar",
        dead_zone_m: float = 0.02, saturation_m: float = 0.1,
        stale_after_ms: float = 300, color: Any = "#4fc3f7",
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Visualize a host-computed virtual joystick around the operator's hand.

        Render-only feedback for a fist-drag joystick: the host decides when
        the fist is closed, the origin, dead zone, saturation and the
        normalized output; the headset infers nothing from hand joints and
        sends no events. One instance per hand; ``side`` is left/right.

        Coordinates: ``origin`` ``[x, y, z]`` and ``displacement`` (raw hand
        offset from the origin) are metres in the same space as
        ``XrFrame.hands`` joint positions (Y up, headset play space) -- copy
        them from ``xr_state`` without any axis conversion. ``frame`` is the
        joystick orientation ``[qx, qy, qz, qw]`` in that space: local -Z is
        forward, +X right, +Y up (typically the head yaw at fist close). The
        component transform must stay identity, as for ``hand_model``.
        ``axes`` is ``[right, forward]`` in -1..1 after dead zone and
        saturation.

        ``mode="planar"`` draws a dead-zone disc and saturation ring in the
        frame's horizontal plane, a ball at the hand and an arrow of
        ``axes * saturation_m`` (e.g. walking). ``mode="lateral"`` draws a
        +/-``saturation_m`` bar along +X with a slider at ``axes[0]`` (e.g.
        turning). ``dead_zone_m`` (0..0.1, default 0.02) and ``saturation_m``
        (0.02..0.3, default 0.1) are metres; bindings of the same name override
        them. ``text`` (e.g. "0.42 m/s") floats 6 cm above the origin.

        Publish a new ``sample`` with every update. The joystick hides in the
        frame when ``active`` is false, no new ``sample`` arrived for
        ``stale_after_ms`` (50..2000, default 300), data is invalid, the
        XR origin/reference space changed (until a newer sample), the runtime
        is suspended, or on disconnect.

        Peer gating: only headsets advertising ``blueprint_hand_ops_v1``
        receive this component; check ``XrSession.stats().peer_capabilities``.
        """
        if side not in ("left", "right"):
            raise ValueError("side must be left or right")
        if mode not in _HAND_JOYSTICK_MODES:
            raise ValueError(f"hand_joystick mode must be one of {', '.join(_HAND_JOYSTICK_MODES)}")
        component_properties = dict(properties or {})
        component_properties.update(side=side, mode=mode, dead_zone_m=dead_zone_m,
            saturation_m=saturation_m, stale_after_ms=stale_after_ms, color=color)
        if (_is_number(dead_zone_m) and _is_number(saturation_m)
                and dead_zone_m >= saturation_m):
            raise ValueError("hand_joystick dead_zone_m must be smaller than saturation_m")
        bindings = {"active": active_binding, "origin": origin_binding,
                    "frame": frame_binding, "axes": axes_binding, "sample": sample_binding}
        bindings.update({key: value for key, value in dict(
            displacement=displacement_binding, dead_zone_m=dead_zone_m_binding,
            saturation_m=saturation_m_binding, text=text_binding, visible=visible_binding,
        ).items() if value})
        return cls(id=id, type="hand_joystick", properties=component_properties,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def fingertip_tactile(
        cls,
        id: str,
        *,
        left_bindings: Mapping[str, str] | None = None,
        right_bindings: Mapping[str, str] | None = None,
        sample_binding: str | None = None,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Per-fingertip tactile feedback drawn on the operator's tracked hands.

        Rest is a nearly invisible point (0.5 mm radius). Contact or shear
        produces a solid-looking sphere (12–26 mm radius); proximity alone
        does not enlarge it. Sphere size and opacity use the same contact
        state, with separate normal and shear thresholds. A host may
        explicitly map motor current to a dimensionless load estimate;
        that is not measured contact force.

        Each hand's bindings map ``normal``, ``tangential``, ``direction``,
        ``proximity`` (5 numbers) and ``status`` (5 integers) to state keys;
        at least one complete hand is required. The optional ``sample``
        binding is a freshness token: tactile age refreshes only when it changes.
        """
        bindings: dict[str, str] = {}
        for side, side_bindings in (
            ("left", left_bindings),
            ("right", right_bindings),
        ):
            if side_bindings is None:
                continue
            prefix = f"{side}_"
            channels = tuple(
                binding.removeprefix(prefix)
                for binding in PRIMITIVES["fingertip_tactile"]["binding_groups"][
                    f"{side}_hand"
                ]
            )
            missing = [channel for channel in channels if not side_bindings.get(channel)]
            if missing:
                raise ValueError(
                    f"{side} fingertip tactile bindings missing: {', '.join(missing)}"
                )
            for channel in channels:
                bindings[f"{side}_{channel}"] = str(side_bindings[channel])
        if not left_bindings and not right_bindings:
            raise ValueError("fingertip tactile requires at least one hand")
        if sample_binding:
            bindings[_FINGERTIP_TACTILE_REFRESH_BINDING] = sample_binding
        if visible_binding:
            bindings["visible"] = visible_binding
        return cls(
            id=id,
            type="fingertip_tactile",
            anchor=_FINGERTIP_TACTILE_DEFAULT_ANCHOR,
            properties=dict(properties or {}),
            bindings=bindings,
            user_overridable=user_overridable,
        )

    @classmethod
    def video_panel(
        cls,
        id: str = "video_panel",
        *,
        follow_camera: bool = _VIDEO_PANEL_FOLLOW_CAMERA,
        visible_binding: str | None = None,
        follow_camera_binding: str | None = None,
        system_performance_text_binding: str | None = None,
        status_state_binding: str | None = None,
        status_text_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Show the mode-owned first-person video view (singleton).

        Blueprint controls the picture's visibility, ``follow_camera`` and
        ``distance`` (metres); video transport is unaffected. Optional status
        and system-performance bindings contain real host-supplied data.
        Teleop keeps one read-only status display beside visible video, or
        in content-sized compact cards below the main view when the picture is hidden,
        minimized, waiting for its first frame, or has no video stream.
        Compact cards keep the same text size, shrink unused width, and wrap
        long messages. Hiding video does not stop status updates or reset recording.

        System performance follows the headset's Show system performance
        setting independently of picture visibility. Video receive/decode/
        display FPS and latency remain separate diagnostics; they do not
        represent host control-loop FPS. When a video retry preserves an old
        picture but no new frames have been displayed for two seconds, video
        diagnostics show no recent frames instead of cached latency.
        Missing/empty host values show no
        empty panel. Clear, disconnect and host replacement invalidate old
        data; reconnect waits for current-session state. Without a host
        status source, Teleop does not invent recording or performance data.
        Status decorations and video controls render in the scene projection,
        without consuming additional OpenXR composition layers when the panel
        is restored.
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("follow_camera", follow_camera)
        bindings: dict[str, str] = {}
        if visible_binding:
            bindings["visible"] = visible_binding
        if follow_camera_binding:
            bindings["follow_camera"] = follow_camera_binding
        if system_performance_text_binding:
            bindings["system_performance_text"] = system_performance_text_binding
        if status_state_binding:
            bindings["status_state"] = status_state_binding
        if status_text_binding:
            bindings["status_text"] = status_text_binding
        return cls(
            id=id,
            type="video_panel",
            properties=component_properties,
            bindings=bindings,
            user_overridable=user_overridable,
        )

    @classmethod
    def controller_help(
        cls,
        id: str = "controller_help",
        *,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Show the mode-owned controller help panel (singleton)."""
        return cls._builtin_view(
            id,
            "controller_help",
            visible_binding=visible_binding,
            properties=properties,
            user_overridable=user_overridable,
        )

    @classmethod
    def control_frame(
        cls,
        id: str = "control_frame",
        *,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Show the mode-owned per-hand control-frame gizmos (singleton)."""
        return cls._builtin_view(
            id,
            "control_frame",
            visible_binding=visible_binding,
            properties=properties,
            user_overridable=user_overridable,
        )

    @classmethod
    def operation_trajectory(
        cls,
        id: str = "operation_trajectory",
        *,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Show the mode-owned end-effector trajectory trail (singleton)."""
        return cls._builtin_view(
            id,
            "operation_trajectory",
            visible_binding=visible_binding,
            properties=properties,
            user_overridable=user_overridable,
        )

    @classmethod
    def dense_map(
        cls,
        id: str = "dense_map",
        *,
        display: str = _DENSE_MAP_DEFAULT_DISPLAY,
        display_binding: str | None = None,
        visible_binding: str | None = None,
        properties: Mapping[str, Any] | None = None,
        user_overridable: bool | None = None,
    ) -> "BlueprintComponent":
        """Headset view of the host's dense map point cloud.

        Map content arrives on the host's media_down result stream, never in
        Blueprint state. ``display`` is ``world`` (1:1 at the host-supplied
        map transform) or ``minimap`` (scaled by ``scale``, ``distance``
        metres ahead of and ``height_below_head`` metres below the viewer).
        """
        component_properties = dict(properties or {})
        component_properties.setdefault("display", display)
        if component_properties["display"] not in _DENSE_MAP_DISPLAYS:
            raise ValueError(f"dense_map display must be one of {', '.join(_DENSE_MAP_DISPLAYS)}")
        bindings = {key: value for key, value in dict(visible=visible_binding,
                    display=display_binding).items() if value}
        return cls(id=id, type="dense_map", properties=component_properties,
                   bindings=bindings, user_overridable=user_overridable)

    @classmethod
    def _builtin_view(
        cls,
        id: str,
        component_type: str,
        *,
        visible_binding: str | None,
        properties: Mapping[str, Any] | None,
        user_overridable: bool | None,
    ) -> "BlueprintComponent":
        bindings = {"visible": visible_binding} if visible_binding else {}
        return cls(
            id=id,
            type=component_type,
            properties=dict(properties or {}),
            bindings=bindings,
            user_overridable=user_overridable,
        )


@dataclass(frozen=True)
class Blueprint:
    blueprint_id: str
    components: tuple[BlueprintComponent, ...]
    revision: int = 1
    schema: str = BLUEPRINT_SCHEMA

    def __post_init__(self) -> None:
        if self.schema != BLUEPRINT_SCHEMA:
            raise ValueError(f"unsupported blueprint schema {self.schema!r}")
        if not isinstance(self.blueprint_id, str) or not self.blueprint_id.strip():
            raise ValueError("blueprint_id must not be empty")
        _required_wire_integer("revision", self.revision, positive=True)
        if len(self.components) > int(LIMITS["components"]):
            raise ValueError("Blueprint component limit exceeded")
        ids = [component.id for component in self.components]
        if len(ids) != len(set(ids)):
            raise ValueError("Blueprint component ids must be unique")
        singleton_types = [
            component.type
            for component in self.components
            if bool(PRIMITIVES[component.type]["singleton"])
        ]
        if len(singleton_types) != len(set(singleton_types)):
            raise ValueError("singleton Blueprint primitive types must be unique")
        self.binding_specs()
        shared = {}
        for component in self.components:
            for key, contract in _menu_contracts(component):
                if key:
                    if key in shared and shared[key] != contract:
                        raise ValueError(f"conflicting shared menu item: {key}")
                    shared[key] = contract

    def to_dict(self) -> dict[str, Any]:
        return {
            "schema": self.schema,
            "blueprint_id": self.blueprint_id,
            "revision": self.revision,
            "components": [component.to_dict() for component in self.components],
        }

    def binding_types(self) -> dict[str, str]:
        return {
            state_key: str(field_spec["type"])
            for state_key, field_spec in self.binding_specs().items()
        }

    def binding_specs(self) -> dict[str, Mapping[str, Any]]:
        result: dict[str, Mapping[str, Any]] = {}
        for component in self.components:
            binding_specs = PRIMITIVES[component.type]["bindings"]
            for property_name, state_key in component.bindings.items():
                field_spec = binding_specs[property_name]
                previous = result.get(state_key)
                value_contract = _binding_value_contract(field_spec)
                if previous is not None and dict(previous) != value_contract:
                    raise ValueError(
                        f"Blueprint state key {state_key!r} has conflicting contracts"
                    )
                result[state_key] = value_contract
        return result

    def validate_state_values(self, values: Mapping[str, Any]) -> None:
        binding_specs = self.binding_specs()
        unknown = set(values) - set(binding_specs)
        if unknown:
            raise ValueError(
                "Blueprint state contains unbound keys: "
                + ", ".join(sorted(unknown))
            )
        for state_key, value in values.items():
            _validate_value(state_key, value, binding_specs[state_key])
        self._validate_atomic_binding_groups(values)

    def _validate_atomic_binding_groups(self, values: Mapping[str, Any]) -> None:
        for component in self.components:
            primitive = PRIMITIVES[component.type]
            if primitive.get("constraints", {}).get("atomic_binding_groups"):
                for members in primitive["binding_groups"].values():
                    present = [component.bindings[m] in values for m in members]
                    if any(present) and not all(present):
                        raise ValueError("Blueprint atomic binding group must be supplied together")


    def validate_event(self, event: "BlueprintEvent") -> None:
        if event.blueprint_id != self.blueprint_id or event.blueprint_revision != self.revision:
            raise ValueError("Blueprint event does not target the active Blueprint revision")
        component = next(
            (item for item in self.components if item.id == event.component_id),
            None,
        )
        if component is None:
            raise ValueError(f"Blueprint event references unknown component {event.component_id!r}")
        primitive = PRIMITIVES[component.type]
        resolved_properties = {
            name: field_spec["default"]
            for name, field_spec in primitive["properties"].items()
            if "default" in field_spec
        }
        resolved_properties.update(component.properties)
        for event_spec in primitive.get("events", {}).values():
            action_property = str(event_spec["action_property"])
            if resolved_properties.get(action_property) == event.action:
                _validate_value(
                    "event value",
                    event.value,
                    {"type": event_spec["value_type"]},
                )
                return
        raise ValueError(
            f"Blueprint component {event.component_id!r} does not declare action {event.action!r}"
        )


@dataclass(frozen=True)
class BlueprintState:
    blueprint_id: str
    blueprint_revision: int
    sequence: int
    timestamp_ns: int
    values: Mapping[str, Any]
    schema: str = BLUEPRINT_STATE_SCHEMA

    def __post_init__(self) -> None:
        if self.schema != BLUEPRINT_STATE_SCHEMA:
            raise ValueError(f"unsupported Blueprint state schema {self.schema!r}")
        if not isinstance(self.blueprint_id, str) or not self.blueprint_id.strip():
            raise ValueError("Blueprint state blueprint_id must not be empty")
        _required_wire_integer("state blueprint_revision", self.blueprint_revision, positive=True)
        _required_wire_integer("state sequence", self.sequence, positive=True)
        _required_wire_integer("state timestamp_ns", self.timestamp_ns, positive=False)
        if len(self.values) > int(LIMITS["state_values"]):
            raise ValueError("Blueprint state value limit exceeded")
        if any(not isinstance(key, str) or not key.strip() for key in self.values):
            raise ValueError("Blueprint state keys must not be empty")
        object.__setattr__(self, "values", _mapping(self.values))

    def to_dict(self) -> dict[str, Any]:
        return {
            "schema": self.schema,
            "blueprint_id": self.blueprint_id,
            "blueprint_revision": self.blueprint_revision,
            "sequence": self.sequence,
            "timestamp_ns": self.timestamp_ns,
            "values": dict(self.values),
        }


@dataclass(frozen=True)
class BlueprintEvent:
    blueprint_id: str
    blueprint_revision: int
    sequence: int
    timestamp_ns: int
    component_id: str
    action: str
    value: Any = None
    schema: str = BLUEPRINT_EVENT_SCHEMA

    def __post_init__(self) -> None:
        if self.schema != BLUEPRINT_EVENT_SCHEMA:
            raise ValueError(f"unsupported Blueprint event schema {self.schema!r}")
        if not isinstance(self.blueprint_id, str) or not self.blueprint_id.strip():
            raise ValueError("Blueprint event blueprint_id must not be empty")
        _required_wire_integer("event blueprint_revision", self.blueprint_revision, positive=True)
        _required_wire_integer("event sequence", self.sequence, positive=True)
        _required_wire_integer("event timestamp_ns", self.timestamp_ns, positive=False)
        if (
            not isinstance(self.component_id, str)
            or not self.component_id.strip()
            or not isinstance(self.action, str)
            or not self.action.strip()
        ):
            raise ValueError("Blueprint event component_id and action must not be empty")

    @classmethod
    def from_dict(cls, value: Mapping[str, Any]) -> "BlueprintEvent":
        schema = str(value.get("schema", ""))
        if schema != BLUEPRINT_EVENT_SCHEMA:
            raise ValueError(f"unsupported Blueprint event schema {schema!r}")
        blueprint_revision = _required_wire_integer(
            "event blueprint_revision", value.get("blueprint_revision"), positive=True
        )
        sequence = _required_wire_integer("event sequence", value.get("sequence"), positive=True)
        timestamp_ns = _required_wire_integer(
            "event timestamp_ns", value.get("timestamp_ns"), positive=False
        )
        return cls(
            schema=schema,
            blueprint_id=value.get("blueprint_id", ""),
            blueprint_revision=blueprint_revision,
            sequence=sequence,
            timestamp_ns=timestamp_ns,
            component_id=value.get("component_id", ""),
            action=value.get("action", ""),
            value=value.get("value"),
        )


class BlueprintClient:
    """Non-blocking Blueprint publisher attached to one ``XrSession``."""

    def __init__(self, native: Any, is_running: Callable[[], bool]) -> None:
        self._native = native
        self._is_running = is_running
        self._lock = threading.Lock()
        self._blueprint_id = ""
        self._blueprint_revision = 0
        self._sequence = 0
        self._values: dict[str, Any] = {}
        self._binding_specs: dict[str, Mapping[str, Any]] = {}
        self._blueprint: Blueprint | None = None

    def set_blueprint(self, blueprint: Blueprint) -> None:
        spec_hash_reader = getattr(self._native, "blueprint_spec_sha256", None)
        if not callable(spec_hash_reader):
            raise RuntimeError(
                "Blueprint backend does not expose its primitive spec hash; "
                "rebuild or redeploy operator_xr"
            )
        native_spec_hash = spec_hash_reader()
        if native_spec_hash != SPEC_SHA256:
            raise RuntimeError(
                "Blueprint primitive spec mismatch between Python and backend: "
                f"python={SPEC_SHA256} backend={native_spec_hash!r}; "
                "rebuild or redeploy operator_xr from one checkout"
            )
        payload = blueprint.to_dict()
        binding_specs = blueprint.binding_specs()
        serialized = json.dumps(payload, separators=(",", ":"), allow_nan=False)
        with self._lock:
            self._native.set_blueprint_json(serialized)
            self._blueprint_id = blueprint.blueprint_id
            self._blueprint_revision = blueprint.revision
            self._sequence = 0
            self._values.clear()
            self._binding_specs = binding_specs
            self._blueprint = blueprint

    def clear(self) -> None:
        with self._lock:
            self._native.clear_blueprint()
            self._blueprint_id = ""
            self._blueprint_revision = 0
            self._sequence = 0
            self._values.clear()
            self._binding_specs.clear()
            self._blueprint = None

    def update(self, values: Mapping[str, Any], *, timestamp_ns: int | None = None) -> int:
        with self._lock:
            if not self._blueprint_id:
                raise RuntimeError("set_blueprint() must be called before blueprint.update()")
            next_values = dict(self._values)
            next_values.update(values)
            for key, value in next_values.items():
                field_spec = self._binding_specs.get(key)
                if field_spec is None:
                    raise ValueError(f"Blueprint state key {key!r} is not bound")
                _validate_value(key, value, field_spec)
            if self._blueprint is not None:
                self._blueprint._validate_atomic_binding_groups(next_values)
            serialized = json.dumps(values, separators=(",", ":"), allow_nan=False)
            update_native = getattr(self._native, "update_blueprint_values_json", None)
            if callable(update_native):
                sequence = int(
                    update_native(
                        serialized,
                        time.time_ns() if timestamp_ns is None else timestamp_ns,
                    )
                )
            else:
                sequence = self._sequence + 1
                state = BlueprintState(
                    blueprint_id=self._blueprint_id,
                    blueprint_revision=self._blueprint_revision,
                    sequence=sequence,
                    timestamp_ns=time.time_ns() if timestamp_ns is None else timestamp_ns,
                    values=next_values,
                )
                self._native.publish_blueprint_state_json(
                    json.dumps(state.to_dict(), separators=(",", ":"), allow_nan=False)
                )
            self._values = next_values
            self._sequence = sequence
            return sequence

    def poll_event(self, timeout: float | None = None) -> BlueprintEvent | None:
        """Consume one received event from the shared SDK queue (capacity 256).

        Overflow drops oldest and increments stats.blueprint_events_dropped.
        Non-increasing wire sequences are deduplicated per connection and
        Blueprint revision. Replacement clears pending events; reconnect resets
        deduplication and does not request replay. Network loss is not recovered.
        Use XrSession.poll_blueprint_event_envelope for receive-generation metadata.
        """
        payload = self._native.poll_blueprint_event_json(timeout)
        if payload is None:
            return None
        value = json.loads(payload)
        if not isinstance(value, dict):
            raise ValueError("Blueprint event must be a JSON object")
        event = BlueprintEvent.from_dict(value)
        with self._lock:
            if self._blueprint is None:
                return None
            if (
                event.blueprint_id != self._blueprint_id
                or event.blueprint_revision != self._blueprint_revision
            ):
                return None
            self._blueprint.validate_event(event)
        return event

    def events(self, timeout: float | None = None) -> Iterator[BlueprintEvent]:
        while self._is_running():
            event = self.poll_event(timeout)
            if event is not None:
                yield event
