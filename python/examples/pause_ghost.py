"""Pause ghosts and conservative legacy selection; no robot control.

Set mode=models only for an APK pinned/verified to support both primitives.
auto requires the actual peer Hello capabilities; local retain_supported and
spec-hash differences do not establish peer support. Without peer evidence auto
keeps existing line ghosts. The host owns capture, matching and resume.
"""
from __future__ import annotations

from operator_xr import Blueprint, BlueprintComponent

CAPABILITY = "blueprint_pause_ghost_v1"


def select_mode(mode: str = "auto", peer_capabilities=None) -> str:
    if mode not in ("auto", "models", "lines", "off"):
        raise ValueError("pause_ghost mode must be auto/models/lines/off")
    capabilities = None if peer_capabilities is None else set(peer_capabilities)
    if mode == "off" or (capabilities is not None and "blueprint_v1" not in capabilities):
        return "off"
    if mode != "auto":
        return mode
    return "models" if capabilities is not None and CAPABILITY in capabilities else "lines"


def components(side: str, mode: str, *, hand_tracking: bool = False):
    """Call select_mode first. line_points is the host's existing line ghost."""
    prefix = f"pause.{side}"
    if mode == "off":
        return []
    if mode == "lines":
        return [BlueprintComponent.path(
            prefix + ".lines", points_binding=prefix + ".line_points",
            visible_binding=prefix + ".visible",
            properties={"color": "#99ccff", "width": 0.005},
        )]
    if mode != "models":
        raise ValueError("resolve pause ghost mode before constructing components")
    bindings = dict(side=side, color_binding="pause.color",
                    visible_binding=prefix + ".visible")
    if hand_tracking:
        return [BlueprintComponent.hand_model(
            prefix + ".hand", joints_binding=prefix + ".joints", **bindings)]
    return [BlueprintComponent.controller_model(
        prefix + ".controller", pose_binding=prefix + ".pose",
        profile_binding=prefix + ".profile", **bindings)]


def valid_hand_snapshot(hand: dict) -> list[float] | None:
    """Extract complete raw xr_state hand poses; never pad missing joints."""
    joints = hand.get("joints", [])
    if not hand.get("active") or len(joints) != 26:
        return None
    values = []
    for index, joint in enumerate(joints):
        pose = joint.get("pose", {})
        if joint.get("joint") != index or not joint.get("tracked") or not pose.get("valid"):
            return None
        position, rotation = pose.get("position", []), pose.get("rotation", [])
        if len(position) != 3 or len(rotation) != 4:
            return None
        values.extend([*position, *rotation])
    # Reuse the canonical SDK value contract, including finite/nonzero poses.
    blueprint = Blueprint("snapshot.check", tuple(components("left", "models", hand_tracking=True)))
    try:
        blueprint.validate_state_values({"pause.left.joints": values})
    except (ValueError, TypeError):
        return None
    return values
