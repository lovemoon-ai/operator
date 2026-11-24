"""Interactive host for real-headset bare-hand operation acceptance.

Simulates the holodeploy bare-hand data-collection flow without a robot, so the
headset-side ``menu_action`` / ``countdown`` / ``hand_joystick`` components,
the shared menu acknowledgements and ``xr_state.ui_capture`` can be exercised
on a real headset. Nothing here commands a robot.

Run it with an SDK that has these components, then connect the headset in
Outside Robot (or launch it straight at this host, see ``--help``)::

  python python/examples/bare_hand_ops_live.py --log /tmp/bare-hand.jsonl

Left palm menu (or left Menu + right ray):

* ``STOP``                 danger row, always accepted, cancels everything.
* ``站立 → 遥操``          enters "teleop" after a 2 s countdown; back is immediate.
* ``开始录制``             3 s countdown, then "recording"; press again to cancel.
* ``结束 mm:ss``           ends the recording; ``成功`` / ``失败`` then appear.

In stand mode a fist on either hand drives a ``hand_joystick`` (left: walk,
right: turn) computed here from the hand joints, as a robot would.

Stdin commands simulate presses and fixtures for unattended checks:
``mode``, ``record``, ``success``, ``failure``, ``stop``, ``joy`` (a 4 s
synthetic joystick 0.45 m in front of the head), ``status``, ``quit``.
``--auto`` runs a scripted walk through every state once connected.

Every received event, acknowledgement, state transition and ``ui_capture``
edge is appended to the JSONL ``--log`` (created exclusively). Event and
``ui_capture`` times are headset ``godot_ticks_ns``, the same domain as
``XrFrame.timestamp_ns``.
"""
from __future__ import annotations

import argparse
from contextlib import suppress
import json
import math
from pathlib import Path
import select
import sys
import time

from operator_xr import (
    BLUEPRINT_HAND_OPS_CAPABILITY,
    XR_STATE_UI_CAPTURE_CAPABILITY,
    Blueprint,
    BlueprintComponent,
    BlueprintTransform,
    BridgeConfig,
    XrSession,
)
from operator_xr._blueprint_spec import SPEC_SHA256

RECORD_COUNTDOWN_MS = 3000
TELEOP_COUNTDOWN_MS = 2000
COUNTDOWN_HZ = 20.0
JOYSTICK_HZ = 30.0
DEAD_ZONE_M = 0.03
SATURATION_M = 0.12
FIST_ENTER_M = 0.050
FIST_EXIT_M = 0.065
FIST_STABLE_S = 0.10
MAX_FRAME_AGE_NS = 250_000_000
PALM, TIPS = 0, (10, 15, 20, 25)
SIDES = ("left", "right")
ACK = {"sequence": "ui.ack.sequence", "result": "ui.ack.result", "text": "ui.ack.text"}


def ack_bindings() -> dict:
    return {
        "ack_sequence_binding": ACK["sequence"],
        "ack_result_binding": ACK["result"],
        "ack_text_binding": ACK["text"],
    }


def build_blueprint(revision: int) -> Blueprint:
    components = [
        BlueprintComponent.menu_action(
            "stop", action="robot.stop", text="STOP", style="danger", order=-100,
            detail="软急停", **ack_bindings(),
        ),
        BlueprintComponent.menu_action(
            "mode", action="mode.toggle", order=0, text_binding="mode.text",
            detail_binding="mode.detail", intent_binding="mode.intent",
            available_binding="mode.available", **ack_bindings(),
        ),
        BlueprintComponent.menu_action(
            "record", action="record.toggle", style="primary", order=10,
            text_binding="record.text", intent_binding="record.intent",
            highlight_binding="record.highlight", available_binding="record.available",
            visible_binding="record.visible", **ack_bindings(),
        ),
        BlueprintComponent.menu_action(
            "success", action="annotate.success", text="成功", order=20,
            intent_binding="annotate.success_intent", visible_binding="annotate.visible",
            **ack_bindings(),
        ),
        BlueprintComponent.menu_action(
            "failure", action="annotate.failure", text="失败", order=21,
            intent_binding="annotate.failure_intent", visible_binding="annotate.visible",
            **ack_bindings(),
        ),
        BlueprintComponent.countdown(
            active_binding="cd.active", remaining_ms_binding="cd.remaining_ms",
            sample_binding="cd.sample", total_ms_binding="cd.total_ms",
            text_binding="cd.text", cancel_hint_binding="cd.hint",
            outcome_binding="cd.outcome", outcome_text_binding="cd.outcome_text",
        ),
        BlueprintComponent.label(
            "status", anchor="head",
            transform=BlueprintTransform(position=(0.0, -0.28, -0.9)),
            text_binding="status.text", properties={"font_size": 24},
        ),
    ]
    for side in SIDES:
        prefix = f"joy.{side}"
        components.append(BlueprintComponent.hand_joystick(
            f"joystick_{side}", side=side, mode="planar" if side == "left" else "lateral",
            active_binding=prefix + ".active", origin_binding=prefix + ".origin",
            frame_binding=prefix + ".frame", axes_binding=prefix + ".axes",
            displacement_binding=prefix + ".displacement", text_binding=prefix + ".text",
            sample_binding=prefix + ".sample", dead_zone_m=DEAD_ZONE_M,
            saturation_m=SATURATION_M,
        ))
    return Blueprint("acceptance.bare_hand_ops", tuple(components), revision=revision)


# --- Geometry -----------------------------------------------------------------

def quat_rotate(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    tx, ty, tz = 2 * (y * vz - z * vy), 2 * (z * vx - x * vz), 2 * (x * vy - y * vx)
    return (vx + w * tx + y * tz - z * ty, vy + w * ty + z * tx - x * tz,
            vz + w * tz + x * ty - y * tx)


def head_yaw_frame(head) -> list[float]:
    """Yaw-only quaternion of the head: local -Z forward, +Y up."""
    forward = quat_rotate(head.rotation, (0.0, 0.0, -1.0))
    yaw = math.atan2(-forward[0], -forward[2])
    return [0.0, math.sin(yaw / 2), 0.0, math.cos(yaw / 2)]


def joystick_axes(displacement, frame, lateral: bool) -> list[float]:
    right = quat_rotate(frame, (1.0, 0.0, 0.0))
    forward = quat_rotate(frame, (0.0, 0.0, -1.0))
    x = sum(a * b for a, b in zip(displacement, right))
    y = 0.0 if lateral else sum(a * b for a, b in zip(displacement, forward))
    magnitude = math.hypot(x, y)
    if magnitude <= DEAD_ZONE_M:
        return [0.0, 0.0]
    scale = (min(magnitude, SATURATION_M) - DEAD_ZONE_M) / (SATURATION_M - DEAD_ZONE_M)
    return [round(x / magnitude * scale, 4), round(y / magnitude * scale, 4)]


def palm_and_curl(hand):
    """Palm position and mean fingertip-to-palm distance, or None."""
    if hand is None or not hand.active:
        return None
    joints = {joint.joint: joint for joint in hand.joints}
    needed = (PALM, *TIPS)
    if any(index not in joints or not joints[index].pose.valid for index in needed):
        return None
    palm = joints[PALM].pose.position
    curl = sum(math.dist(joints[tip].pose.position, palm) for tip in TIPS) / len(TIPS)
    return palm, curl


# --- Host logic ------------------------------------------------------------------

class Demo:
    def __init__(self, session, log):
        self.session = session
        self.log = log
        self.mode = "stand"
        self.rec = "idle"
        self.episode = 0
        self.recording_started = 0.0
        self.countdown = None  # {"kind", "deadline", "total_ms"}
        self.cd_sample = 0
        self.last_cd_publish = 0.0
        self.fists = {side: {"active": False, "since": None, "origin": None,
                             "frame": None, "sample": 0} for side in SIDES}
        self.synthetic_until = 0.0
        self.last_joy_publish = 0.0
        self.capture = {side: False for side in SIDES}
        self.revision = 0

    def record(self, event: str, **details) -> None:
        self.log.write(json.dumps({"event": event, "host_time_ns": time.time_ns(), **details},
                                  ensure_ascii=False, allow_nan=False) + "\n")
        self.log.flush()

    # Menu state ---------------------------------------------------------------
    def menu_values(self) -> dict:
        teleop = self.mode == "teleop"
        counting = self.countdown is not None
        record_kind = counting and self.countdown["kind"] == "record"
        if self.rec == "recording":
            elapsed = int(time.monotonic() - self.recording_started)
            record_text, record_intent = f"结束 {elapsed // 60:02d}:{elapsed % 60:02d}", "stop"
        elif record_kind:
            record_text, record_intent = "取消录制", "cancel"
        else:
            record_text, record_intent = "开始录制", "start"
        status = f"模式 {'遥操' if teleop else '站立'} · 录制 {self.rec}"
        return {
            "mode.text": "遥操 → 站立" if teleop else "站立 → 遥操",
            "mode.detail": "立即切换" if teleop else "2 秒倒计时",
            "mode.intent": "enter_stand" if teleop else "enter_teleop",
            "mode.available": self.rec in ("idle", "annotate") and not record_kind,
            "record.text": record_text,
            "record.intent": record_intent,
            "record.highlight": self.rec == "recording",
            "record.available": not (counting and not record_kind),
            "record.visible": self.rec != "annotate",
            "annotate.visible": self.rec == "annotate",
            "annotate.success_intent": f"success:{self.episode}",
            "annotate.failure_intent": f"failure:{self.episode}",
            "status.text": status,
        }

    def publish(self, extra: dict | None = None) -> None:
        values = self.menu_values()
        values.update(extra or {})
        self.session.blueprint.update(values)

    def ack(self, event, result: str, text: str, extra: dict | None = None) -> None:
        values = dict(extra or {})
        if event is not None:
            values.update({ACK["sequence"]: event.sequence, ACK["result"]: result,
                           ACK["text"]: text})
        self.publish(values)
        self.record("ack", sequence=getattr(event, "sequence", None), result=result, text=text,
                    mode=self.mode, rec=self.rec)
        print(f"  ack {result}: {text}  [mode={self.mode} rec={self.rec}]")

    # Countdown ----------------------------------------------------------------
    def start_countdown(self, kind: str, total_ms: int, text: str) -> dict:
        self.countdown = {"kind": kind, "deadline": time.monotonic() + total_ms / 1000,
                          "total_ms": total_ms, "text": text}
        self.record("countdown_start", kind=kind, total_ms=total_ms)
        return self.countdown_values()

    def countdown_values(self) -> dict:
        assert self.countdown is not None
        self.cd_sample += 1
        self.last_cd_publish = time.monotonic()
        remaining = max(0.0, (self.countdown["deadline"] - time.monotonic()) * 1000)
        return {"cd.active": True, "cd.remaining_ms": round(remaining, 1),
                "cd.total_ms": self.countdown["total_ms"], "cd.sample": self.cd_sample,
                "cd.text": self.countdown["text"], "cd.hint": "再按一次取消",
                "cd.outcome": "", "cd.outcome_text": ""}

    def end_countdown(self, outcome: str, text: str) -> dict:
        kind = self.countdown["kind"] if self.countdown else ""
        self.countdown = None
        self.cd_sample += 1
        self.record("countdown_end", kind=kind, outcome=outcome, text=text)
        return {"cd.active": False, "cd.remaining_ms": 0, "cd.sample": self.cd_sample,
                "cd.outcome": outcome, "cd.outcome_text": text}

    def tick_countdown(self) -> None:
        if self.countdown is None:
            return
        if time.monotonic() >= self.countdown["deadline"]:
            kind = self.countdown["kind"]
            if kind == "record":
                self.rec = "recording"
                self.episode += 1
                self.recording_started = time.monotonic()
                values = self.end_countdown("started", "已开始录制")
            else:
                self.mode = "teleop"
                values = self.end_countdown("started", "已进入遥操")
            self.record("transition", mode=self.mode, rec=self.rec, episode=self.episode)
            print(f"  countdown done -> mode={self.mode} rec={self.rec}")
            self.publish(values)
        elif time.monotonic() - self.last_cd_publish >= 1 / COUNTDOWN_HZ:
            self.publish(self.countdown_values())

    # Events -------------------------------------------------------------------
    def handle(self, component: str, value, event=None) -> None:
        intent = value if isinstance(value, str) else ""
        self.record("press", component=component, intent=intent,
                    sequence=getattr(event, "sequence", None),
                    headset_timestamp_ns=getattr(event, "timestamp_ns", None),
                    simulated=event is None)
        print(f"press {component} intent={intent!r}")
        if component == "stop":
            extra = self.end_countdown("cancelled", "已取消：STOP") if self.countdown else {}
            self.mode, self.rec = "stand", "idle"
            self.ack(event, "accepted", "已软急停", extra)
            return
        if component == "mode":
            expected = "enter_stand" if self.mode == "teleop" else "enter_teleop"
            if event is not None and intent != expected:
                self.ack(event, "rejected", "状态已变化")
            elif self.countdown is not None:
                self.ack(event, "rejected", "倒计时进行中")
            elif self.rec == "recording":
                self.ack(event, "rejected", "录制中不能切换")
            elif self.mode == "teleop":
                self.mode = "stand"
                self.ack(event, "accepted", "已回到站立")
            else:
                extra = self.start_countdown("teleop", TELEOP_COUNTDOWN_MS, "进入遥操")
                self.ack(event, "deferred", "倒计时中", extra)
            return
        if component == "record":
            if self.countdown is not None and self.countdown["kind"] == "record":
                if event is not None and intent != "cancel":
                    self.ack(event, "rejected", "状态已变化")
                else:
                    self.ack(event, "accepted", "已取消",
                             self.end_countdown("cancelled", "已取消录制"))
            elif self.rec == "idle":
                if event is not None and intent != "start":
                    self.ack(event, "rejected", "状态已变化")
                elif self.countdown is not None:
                    self.ack(event, "rejected", "倒计时进行中")
                else:
                    extra = self.start_countdown("record", RECORD_COUNTDOWN_MS, "开始录制")
                    self.ack(event, "deferred", "倒计时中", extra)
            elif self.rec == "recording":
                if event is not None and intent != "stop":
                    self.ack(event, "rejected", "状态已变化")
                else:
                    self.rec = "annotate"
                    self.record("transition", mode=self.mode, rec=self.rec, episode=self.episode,
                                stop_pressed_ns=getattr(event, "timestamp_ns", None))
                    self.ack(event, "accepted", "已结束，请标注")
            else:
                self.ack(event, "rejected", "请先标注")
            return
        if component in ("success", "failure"):
            expected = f"{component}:{self.episode}"
            if self.rec != "annotate" or (event is not None and intent != expected):
                self.ack(event, "rejected", "不是当前 episode")
            else:
                self.rec = "idle"
                self.record("annotation", episode=self.episode, result=component)
                self.ack(event, "accepted", "已标注" + ("成功" if component == "success" else "失败"))
            return
        print(f"  unknown component {component!r}")

    # Joystick -------------------------------------------------------------------
    def tick_joystick(self, frame) -> None:
        now = time.monotonic()
        if now - self.last_joy_publish < 1 / JOYSTICK_HZ:
            return
        self.last_joy_publish = now
        values = {}
        for side in SIDES:
            state = self.fists[side]
            prefix = f"joy.{side}"
            sample = palm_and_curl(getattr(frame.hands, side)) if frame is not None else None
            synthetic = now < self.synthetic_until and frame is not None and frame.head is not None
            if synthetic:
                frame_q = head_yaw_frame(frame.head)
                fwd = quat_rotate(frame_q, (0.0, 0.0, -0.45))
                lateral = quat_rotate(frame_q, (0.12 if side == "right" else -0.12, 0.0, 0.0))
                origin = [frame.head.position[0] + fwd[0] + lateral[0],
                          frame.head.position[1] - 0.25,
                          frame.head.position[2] + fwd[2] + lateral[2]]
                phase = (now % 2.0) / 2.0 * math.tau
                local = (math.cos(phase) * 0.10, 0.0, -math.sin(phase) * 0.10)
                displacement = list(quat_rotate(frame_q, local))
                state.update(active=True, origin=origin, frame=frame_q)
            else:
                fist = False
                if self.mode == "stand" and sample is not None:
                    curl = sample[1]
                    if state["active"]:
                        fist = curl < FIST_EXIT_M
                    elif curl < FIST_ENTER_M:
                        state["since"] = state["since"] or now
                        fist = now - state["since"] >= FIST_STABLE_S
                    else:
                        state["since"] = None
                if fist and not state["active"]:
                    state.update(active=True, origin=list(sample[0]), frame=head_yaw_frame(frame.head))
                    self.record("fist", side=side, origin=state["origin"])
                elif not fist and state["active"]:
                    state.update(active=False, since=None)
                    self.record("fist_release", side=side)
                displacement = ([b - a for a, b in zip(state["origin"], sample[0])]
                                if state["active"] else [0.0, 0.0, 0.0])
            state["sample"] += 1
            values[prefix + ".sample"] = state["sample"]
            values[prefix + ".active"] = state["active"]
            if state["active"]:
                axes = joystick_axes(displacement, state["frame"], lateral=side == "right")
                values.update({prefix + ".origin": state["origin"], prefix + ".frame": state["frame"],
                               prefix + ".displacement": displacement, prefix + ".axes": axes,
                               prefix + ".text": (f"{axes[1] * 0.6:+.2f} m/s" if side == "left"
                                                  else f"{-axes[0] * 45:+.0f}°/s")})
        self.session.blueprint.update(values)

    def track_ui_capture(self, frame) -> None:
        capture = frame.ui_capture
        if capture is None:
            return
        for side in SIDES:
            part = getattr(capture, side)
            if part.active != self.capture[side]:
                self.capture[side] = part.active
                self.record("ui_capture", side=side, active=part.active, since_ns=part.since_ns,
                            frame_timestamp_ns=frame.timestamp_ns)
                print(f"ui_capture {side}={'on' if part.active else 'off'} since_ns={part.since_ns}")


AUTO_SCRIPT = (
    (2.0, "record"), (4.0, None), (0.5, "record"), (3.0, "success"),
    (1.5, "record"), (1.0, "record"), (2.0, "mode"), (3.0, "mode"),
    (1.5, "joy"), (5.0, "stop"), (2.0, None),
)


def main(argv=None) -> None:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--log", type=Path, required=True, help="new JSONL file; never overwrites")
    parser.add_argument("--name", default="bare-hand-ops-acceptance")
    parser.add_argument("--auto", action="store_true",
                        help="after connecting, simulate a scripted press sequence and exit")
    args = parser.parse_args(argv)
    with suppress(AttributeError):
        sys.stdout.reconfigure(line_buffering=True)  # progress stays visible when piped

    with args.log.open("x", encoding="utf-8") as log:
        with XrSession(BridgeConfig(name=args.name)) as session:
            demo = Demo(session, log)
            demo.record("start", spec_sha256=SPEC_SHA256, auto=args.auto)
            print("Waiting for the headset (Outside Robot). Commands: mode record success "
                  "failure stop joy status quit")
            connection = None
            active = False
            auto_steps = list(AUTO_SCRIPT)
            next_auto = None
            last_clock = 0.0
            stdin_open = True
            try:
                while session.is_running:
                    stats = session.stats()
                    current = (stats.generation, stats.connection_generation)
                    if connection != current or (active and not stats.connected):
                        connection = current
                        active = False
                        demo.record("connection", connected=stats.connected,
                                    peer_capabilities=list(stats.peer_capabilities))
                    if stats.connected and stats.blueprint_supported and not active:
                        caps = set(stats.peer_capabilities)
                        missing = [c for c in (BLUEPRINT_HAND_OPS_CAPABILITY,
                                               XR_STATE_UI_CAPTURE_CAPABILITY) if c not in caps]
                        print("connected; peer capabilities:", sorted(caps))
                        if missing:
                            print("WARNING: headset lacks", missing,
                                  "- the bridge strips the bare-hand components")
                        demo.record("peer", capabilities=sorted(caps), missing=missing)
                        demo.revision += 1
                        session.blueprint.set_blueprint(build_blueprint(demo.revision))
                        demo.publish({"cd.active": False, "cd.remaining_ms": 0, "cd.sample": 0,
                                      **{f"joy.{s}.active": False for s in SIDES},
                                      **{f"joy.{s}.sample": 0 for s in SIDES}})
                        active = True
                        next_auto = time.monotonic() + 3.0 if args.auto else None

                    command = None
                    readable, _, _ = select.select([sys.stdin] if stdin_open else [], [], [], 0.01)
                    if readable:
                        line = sys.stdin.readline()
                        if line:
                            command = line.strip().lower()
                        elif args.auto:
                            stdin_open = False  # Background auto runs may have no terminal.
                        else:
                            command = "quit"
                    if active and next_auto is not None and time.monotonic() >= next_auto:
                        if not auto_steps:
                            command = "quit"
                        else:
                            delay, step = auto_steps.pop(0)
                            command = step
                            next_auto = time.monotonic() + delay
                            if step:
                                print(f"[auto] {step}")
                    if command in ("quit", "q"):
                        break
                    if command == "status":
                        print(stats, f"mode={demo.mode} rec={demo.rec}")
                    elif command == "joy" and active:
                        demo.synthetic_until = time.monotonic() + 4.0
                        demo.record("synthetic_joystick", seconds=4.0)
                    elif command in ("mode", "record", "success", "failure", "stop") and active:
                        value = demo.menu_values().get(
                            {"mode": "mode.intent", "record": "record.intent"}.get(command, ""), "")
                        demo.handle(command, value)
                    elif command:
                        print("Commands: mode record success failure stop joy status quit")

                    if not active:
                        continue
                    while (event := session.blueprint.poll_event(timeout=0)) is not None:
                        demo.handle(event.component_id, event.value, event)
                    demo.tick_countdown()
                    snapshot = session.latest_snapshot()
                    frame = None
                    if snapshot is not None and snapshot.age_ns <= MAX_FRAME_AGE_NS:
                        frame = snapshot.frame
                        demo.track_ui_capture(frame)
                    demo.tick_joystick(frame)
                    if demo.rec == "recording" and time.monotonic() - last_clock >= 0.5:
                        last_clock = time.monotonic()
                        demo.publish()  # refresh the "结束 mm:ss" text
            except KeyboardInterrupt:
                pass
            finally:
                with suppress(RuntimeError):
                    session.blueprint.clear()
                demo.record("stop")


if __name__ == "__main__":
    main()
