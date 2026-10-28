"""Interactive host for real-headset pause ghost acceptance.

With the pinned candidate SDK installed:
  python python/examples/pause_ghost_live.py --compat models --log /tmp/ghost.jsonl

Default compatibility is lines. models explicitly asserts that the installed APK
supports controller_model/hand_model; it is not a capability probe. Connect the
headset in Outside Robot. Commands: capture/freeze, follow (15 Hz), hide, show,
blue, green, red, controllers, hands, clear, status, quit. These never control a
robot. Capture replaces both sides; incomplete samples stay hidden. Frozen
samples are not refreshed. After recenter, clear and capture again. Save logcat
and visual evidence separately: this log cannot prove aim/grip alignment.
"""
from __future__ import annotations

import argparse
from contextlib import suppress
from importlib.metadata import version
import json
from pathlib import Path
import select
import sys
import time

from operator_xr import Blueprint, BlueprintComponent, BridgeConfig, XrSession
from operator_xr._blueprint_spec import SPEC_SHA256
from pause_ghost import components, valid_hand_snapshot

SIDES = ("left", "right")
COLORS = {"blue": "#99ccff", "green": "#00ff00", "red": "#ff0000"}


def controller_snapshot(controller):
    """Validate the exported pose unchanged; never infer grip or add offsets."""
    if controller is None or not controller.pose.valid:
        return None
    pose = [*controller.pose.position, *controller.pose.rotation]
    check = Blueprint("check", tuple(components("left", "models")))
    try:
        check.validate_state_values({"pause.left.pose": pose})
    except (TypeError, ValueError):
        return None
    return pose


def hand_snapshot(hand):
    if hand is None:
        return None
    return valid_hand_snapshot({
        "active": hand.active,
        "joints": [{
            "joint": joint.joint, "tracked": joint.tracked,
            "pose": {"valid": joint.pose.valid, "position": joint.pose.position,
                     "rotation": joint.pose.rotation},
        } for joint in hand.joints],
    })


def line_points(values, hand_tracking):
    """Legacy geometry; lines do not claim controller grip registration."""
    if hand_tracking:
        order = (1, 2, 3, 4, 5, 1, 6, 7, 8, 9, 10, 1, 11, 12, 13, 14, 15,
                 1, 16, 17, 18, 19, 20, 1, 21, 22, 23, 24, 25)
        return [number for joint in order for number in values[joint * 7:joint * 7 + 3]]
    x, y, z, qx, qy, qz, qw = values
    norm = (qx*qx + qy*qy + qz*qz + qw*qw) ** 0.5
    qx, qy, qz, qw = (q / norm for q in (qx, qy, qz, qw))
    # A 12 cm local -Z segment rotated by the exported quaternion.
    return [x, y, z, x - .24*(qx*qz + qw*qy),
            y - .24*(qy*qz - qw*qx), z - .12*(1 - 2*(qx*qx + qy*qy))]


def build_blueprint(mode, hand_tracking, revision):
    nodes = []
    for side in SIDES:
        if mode == "models":
            nodes.extend(components(side, mode, hand_tracking=hand_tracking))
        else:
            prefix = "pause." + side
            nodes.append(BlueprintComponent.path(
                prefix + ".lines", points_binding=prefix + ".line_points",
                visible_binding=prefix + ".visible", color_binding="pause.color",
                properties={"width": .005},
            ))
    return Blueprint("acceptance.pause_ghost", tuple(nodes), revision=revision)


def capture_values(frame, mode, hand_tracking, color):
    """Use one atomic frame; never combine joints/poses from older frames."""
    values = {"pause.color": color}
    for side in SIDES:
        prefix = "pause." + side
        controller = getattr(frame.controllers, side)
        data = (hand_snapshot(getattr(frame.hands, side)) if hand_tracking
                else controller_snapshot(controller))
        values[prefix + ".visible"] = data is not None
        if data is None:
            continue
        if mode == "lines":
            values[prefix + ".line_points"] = line_points(data, hand_tracking)
        elif hand_tracking:
            values[prefix + ".joints"] = data
        else:
            values[prefix + ".pose"] = data
            values[prefix + ".profile"] = controller.interaction_profile
    return values


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compat", choices=("lines", "models"), default="lines")
    parser.add_argument("--input", choices=("controllers", "hands"), default="controllers")
    parser.add_argument("--log", type=Path, required=True, help="new JSONL file; never overwrites")
    parser.add_argument("--name", default="pause-ghost-acceptance")
    args = parser.parse_args(argv)
    hand_tracking = args.input == "hands"
    color = COLORS["blue"]
    revision = 0
    active = following = False
    last_values = {}
    last_publish = 0.0
    connection = None

    with args.log.open("x", encoding="utf-8") as log:
        def record(event, **details):
            log.write(json.dumps({"event": event, "host_time_ns": time.time_ns(),
                                  **details}, allow_nan=False) + "\n")
            log.flush()

        record("start", compatibility=args.compat, input=args.input,
               sdk_version=version("operator-xr"), spec_sha256=SPEC_SHA256)
        with XrSession(BridgeConfig(name=args.name)) as session:
            print("Connect in Outside Robot; type status or a command listed in --help.")
            try:
                while session.is_running:
                    stats = session.stats()
                    current = (stats.generation, stats.connection_generation)
                    if connection != current or not stats.connected:
                        if active:
                            session.blueprint.clear()
                            record("clear", reason="connection_changed_or_disconnected")
                        active = following = False
                        last_values = {}
                        if connection != current:
                            record("connection", generation=current[0],
                                   connection_generation=current[1], connected=stats.connected)
                        connection = current
                    readable, _, _ = select.select([sys.stdin], [], [], .03)
                    command = None
                    if readable:
                        line = sys.stdin.readline()
                        if not line:
                            break
                        command = line.strip().lower()
                    if command in ("quit", "q"):
                        break
                    if command == "status":
                        print(stats)
                        record("status", connected=stats.connected,
                               blueprint_supported=stats.blueprint_supported,
                               generation=stats.generation,
                               connection_generation=stats.connection_generation)
                    elif command in ("clear", "controllers", "hands"):
                        session.blueprint.clear()
                        active = following = False
                        last_values = {}
                        if command != "clear":
                            hand_tracking = command == "hands"
                        record("clear", reason=command)
                    elif command in COLORS:
                        color = COLORS[command]
                        if active:
                            session.blueprint.update({"pause.color": color})
                        record("color", value=color)
                    elif command in ("hide", "show") and active:
                        values = {f"pause.{side}.visible": command == "show"
                                  and last_values.get(f"pause.{side}.visible", False)
                                  for side in SIDES}
                        if command == "hide":
                            following = False
                        session.blueprint.update(values)
                        record(command, values=values)
                    elif command not in (None, "", "status", "capture", "freeze", "follow"):
                        print("Commands: capture freeze follow hide show blue green red controllers hands clear status quit")
                    capture = command in ("capture", "freeze", "follow")
                    if not capture and not (following and time.monotonic() - last_publish >= 1/15):
                        continue
                    snapshot = session.latest_snapshot()
                    if (snapshot is None or not snapshot.connected or snapshot.age_ns > 250_000_000
                            or (snapshot.generation, snapshot.connection_generation) != current
                            or not stats.connected or not stats.blueprint_supported):
                        if capture:
                            print("No fresh connected Blueprint-capable sample; nothing captured.")
                        continue
                    if capture:
                        revision += 1
                        session.blueprint.set_blueprint(build_blueprint(args.compat, hand_tracking, revision))
                        following = command == "follow"
                        active = True
                    values = capture_values(snapshot.frame, args.compat, hand_tracking, color)
                    session.blueprint.update(values)
                    last_values = values
                    last_publish = time.monotonic()
                    record("sample", revision=revision, following=following, values=values,
                           input="hands" if hand_tracking else "controllers",
                           controller_profiles={side: getattr(snapshot.frame.controllers, side).interaction_profile
                                                if getattr(snapshot.frame.controllers, side) else ""
                                                for side in SIDES},
                           frame_id=snapshot.frame.frame_id,
                           headset_timestamp_ns=snapshot.frame.timestamp_ns,
                           coordinate_space=snapshot.frame.coordinate_space,
                           generation=snapshot.generation,
                           connection_generation=snapshot.connection_generation,
                           receive_sequence=snapshot.receive_sequence, age_ns=snapshot.age_ns,
                           received_timestamp_ns=snapshot.received_timestamp_ns,
                           time_domain_id=snapshot.time_domain_id)
                    if capture:
                        print("Captured", {side: values[f"pause.{side}.visible"] for side in SIDES})
            except KeyboardInterrupt:
                pass
            finally:
                with suppress(RuntimeError):
                    session.blueprint.clear()
                record("stop")


if __name__ == "__main__":
    main()
