"""One headset, several robots: a host-side 1:N control loop.

The headset keeps its single host session (see
``claw/architecture/multi-robot.md``). This module fans that session's
``XrFrame`` stream out to several user-owned robots in one host process, with
explicit control focus so that the operator always knows which robots a
gesture can move.

Safety rules enforced here, in addition to each robot's own limits:

* A robot outside the focus set never receives a command. Losing focus stops
  the robot and resets its retargeter.
* Every robot starts *latched*, and so does a robot that gains focus or
  outlives a watchdog stop: it ignores commands until its retargeter reports
  the deadman released (returns ``None``) at least once. Moving focus while a
  grip is held therefore never starts the new robot. The latch contract is
  "``None`` means no command": a retargeter that never returns ``None``
  (for example body-tracking ``OperatorRetargeter(source="body")``, which
  has no deadman) keeps its robot latched and never moves it. Any ``None``
  clears the latch, including one caused by lost tracking or an invalid
  robot state, so retargeters must re-anchor after ``reset()`` (as
  ``PoseDeltaRetargeter`` does) rather than jump to an absolute target.
* The XR frame watchdog stops every robot, not only the focused ones.
* Any exception stops and disconnects every robot before it propagates
  (fail-stop-all); one robot's failure is never silently isolated.
"""

from __future__ import annotations

from dataclasses import dataclass
import sys
import threading
import time
from types import MappingProxyType
from typing import Callable, Collection, Iterable, Mapping

from .ik import IKSolver
from .models import XrFrame
from .retargeting import Retargeter
from .robot import EndEffectorTarget, Robot
from .session import BridgeConfig, DEFAULT_XR_STREAMS, XrSession


@dataclass(frozen=True)
class FleetMember:
    """One robot driven from the shared XR stream."""

    name: str
    robot: Robot
    retargeter: Retargeter
    ik: IKSolver | None = None

    def __post_init__(self) -> None:
        if not isinstance(self.name, str) or not self.name.strip():
            raise ValueError("fleet member name must not be empty")


#: Returns the member names that may move for this frame, or ``None`` to keep
#: the current focus. Unknown names raise ``ValueError``.
FocusSelector = Callable[[XrFrame], "Collection[str] | None"]


@dataclass(frozen=True)
class FleetStats:
    frames: int
    commands: Mapping[str, int]
    watchdog_stops: int
    focus_changes: int
    started_monotonic: float
    ended_monotonic: float


class CycleFocus:
    """Moves single-robot focus to the next member on a button press edge.

    ``CycleFocus(["arm_a", "arm_b"], hand="left", button="by_button")`` gives
    the left Y button the role of "next robot". The first name starts focused.
    """

    def __init__(
        self,
        names: Iterable[str],
        *,
        hand: str = "left",
        button: str = "by_button",
        threshold: float = 0.5,
    ) -> None:
        self.names = tuple(names)
        if not self.names:
            raise ValueError("CycleFocus needs at least one member name")
        if len(set(self.names)) != len(self.names):
            raise ValueError("CycleFocus member names must be unique")
        if hand not in {"left", "right"}:
            raise ValueError("hand must be 'left' or 'right'")
        self.hand = hand
        self.button = button
        self.threshold = float(threshold)
        self._index = 0
        # Start "pressed" so a button already held at startup is not an edge.
        self._was_pressed = True

    @property
    def current(self) -> str:
        return self.names[self._index]

    def __call__(self, frame: XrFrame) -> Collection[str]:
        controller = getattr(frame.controllers, self.hand)
        pressed = (
            controller is not None
            and controller.input.value(self.button) >= self.threshold
        )
        if pressed and not self._was_pressed:
            self._index = (self._index + 1) % len(self.names)
        self._was_pressed = pressed
        return (self.current,)


def _required_streams(members: Iterable[FleetMember]) -> tuple[str, ...]:
    streams: list[str] = []
    for member in members:
        for stream in getattr(member.retargeter, "required_streams", DEFAULT_XR_STREAMS):
            if stream not in streams:
                streams.append(stream)
    return tuple(streams) or DEFAULT_XR_STREAMS


def run_fleet(
    members: Iterable[FleetMember],
    *,
    session: XrSession | None = None,
    focus: FocusSelector | None = None,
    initial_focus: Collection[str] | None = None,
    watchdog_timeout: float = 0.5,
    frame_timeout: float = 0.05,
    stop_event: threading.Event | None = None,
) -> FleetStats:
    """Drive several robots from one XR session until ``stop_event``/Ctrl-C.

    Without ``focus`` the focus set is fixed to ``initial_focus`` (default:
    every member). That is the right mode when each retargeter reads a
    different hand, e.g. left controller → arm A, right controller → arm B.
    Several members bound to the same hand while all focused move together;
    that is allowed but must be chosen explicitly by the caller.
    """
    fleet = tuple(members)
    if not fleet:
        raise ValueError("run_fleet needs at least one member")
    if any(not isinstance(member, FleetMember) for member in fleet):
        raise ValueError("run_fleet members must be FleetMember values")
    names = tuple(member.name for member in fleet)
    if len(set(names)) != len(names):
        raise ValueError("fleet member names must be unique")
    known = frozenset(names)

    def checked(selection: Collection[str]) -> frozenset[str]:
        if isinstance(selection, str):
            selection = (selection,)
        chosen = frozenset(selection)
        unknown = chosen - known
        if unknown:
            raise ValueError(f"focus names unknown fleet members: {sorted(unknown)}")
        return chosen

    focused = checked(initial_focus) if initial_focus is not None else known
    required = _required_streams(fleet)
    owns_session = session is None
    if session is None:
        session = XrSession(BridgeConfig(streams=required))
    elif isinstance(getattr(session, "config", None), BridgeConfig):
        missing = set(required) - set(session.config.streams)
        if missing:
            raise ValueError(f"session is missing retargeter streams: {sorted(missing)}")
    stop_event = stop_event or threading.Event()

    by_name = {member.name: member for member in fleet}
    commands = {name: 0 for name in names}
    # A member is latched until its retargeter reports the deadman released,
    # so a grip already held at startup or at a focus change never moves it.
    latched = {name: True for name in names}
    active = {name: False for name in names}
    connected: list[FleetMember] = []
    frames = watchdog_stops = focus_changes = 0
    frame_id = 0
    started = time.monotonic()
    last_frame_at = started
    watchdog_fired = False
    session_start_attempted = False

    def release(member: FleetMember, reason: str) -> None:
        member.robot.stop(reason)
        member.retargeter.reset()
        active[member.name] = False

    try:
        for member in fleet:
            # Recorded before connect(): a connect that acquires a resource
            # and then raises still requires teardown.
            connected.append(member)
            member.robot.connect()
        if owns_session:
            session_start_attempted = True
            session.start()
        while not stop_event.is_set():
            frame = session.wait_next(frame_id, frame_timeout)
            now = time.monotonic()
            if frame is None:
                if not bool(getattr(session, "is_running", True)):
                    break
                if now - last_frame_at >= watchdog_timeout and not watchdog_fired:
                    for member in fleet:
                        release(member, "XR frame watchdog timeout")
                        latched[member.name] = True
                    watchdog_stops += 1
                    watchdog_fired = True
                continue
            frame_id = frame.frame_id
            last_frame_at = now
            watchdog_fired = False
            frames += 1

            if focus is not None:
                selection = focus(frame)
                if selection is not None:
                    chosen = checked(selection)
                    if chosen != focused:
                        focus_changes += 1
                        for name in focused - chosen:
                            release(by_name[name], "fleet focus moved away")
                        for name in chosen - focused:
                            by_name[name].retargeter.reset()
                            latched[name] = True
                        focused = chosen

            for member in fleet:
                if member.name not in focused:
                    continue
                state = member.robot.read_state()
                command = member.retargeter.retarget(frame, state)
                if command is None:
                    latched[member.name] = False
                    if active[member.name]:
                        member.robot.stop("operator deadman released")
                        active[member.name] = False
                    continue
                if latched[member.name]:
                    # Focus arrived with the deadman held: do not move until
                    # the operator releases and re-engages. Reset so the
                    # retargeter does not keep a reference captured now.
                    member.retargeter.reset()
                    continue
                if isinstance(command, EndEffectorTarget) and member.ik is not None:
                    command = member.ik.solve(command, state)
                member.robot.write(command)
                commands[member.name] += 1
                active[member.name] = True
    finally:
        primary_error = sys.exc_info()[1]
        cleanup_errors: list[BaseException] = []
        for member in connected:
            try:
                member.robot.stop("operator_xr fleet loop ended")
            except BaseException as error:
                cleanup_errors.append(error)
            try:
                member.robot.disconnect()
            except BaseException as error:
                cleanup_errors.append(error)
        if owns_session and session_start_attempted:
            try:
                session.close()
            except BaseException as error:
                cleanup_errors.append(error)
        if primary_error is None and cleanup_errors:
            raise cleanup_errors[0]
        if primary_error is not None and cleanup_errors:
            add_note = getattr(primary_error, "add_note", None)
            if add_note is not None:
                for error in cleanup_errors:
                    add_note(f"operator_xr fleet cleanup also failed: {error!r}")
    return FleetStats(
        frames,
        MappingProxyType(dict(commands)),
        watchdog_stops,
        focus_changes,
        started,
        time.monotonic(),
    )
