"""Byte-level pieces of the headset-facing protocol the relay speaks downstream.

The relay dials each robot's ``XrSession`` bridge exactly as the headset does,
so these helpers mirror ``teleop-protocol`` (command envelope) and the
``xr-bridge`` timed-video codec. They are deliberately small and pure.
"""

from __future__ import annotations

import socket
import struct
from dataclasses import dataclass
from typing import Sequence

from .._blueprint_spec import SPEC_SHA256

#: Properties of the relay-to-robot link itself, advertised in every robot
#: ``Hello``: the relay speaks ``XrStateFrame`` and reads only dedicated
#: telemetry, so the bridge never interleaves legacy telemetry on ctrl.
LINK_CAPABILITIES = ("xr_state_v1", "dedicated_telemetry_v1")

#: What a robot is told before any headset is connected to the relay: the
#: link plus the relay's own Blueprint contract (it renders the focus label
#: and caches robot Blueprints). No optional headset feature is claimed, so a
#: robot that reads ``peer_capabilities`` picks its conservative fallback.
BASELINE_CAPABILITIES = LINK_CAPABILITIES + ("blueprint_v1", f"blueprint_v1@sha256:{SPEC_SHA256}")

#: Headset capabilities the relay carries end to end and therefore forwards
#: verbatim to every robot. Blueprint features pass through because the relay
#: forwards the components untouched and the upstream bridge applies the same
#: per-connection gate toward the headset. ``capture_streams_v1`` is
#: deliberately absent: the relay does not carry headset media, so robots see
#: the documented "capture unsupported" status. Unknown, newer tokens are
#: dropped too: claiming a feature the relay has not been taught could promise
#: a robot something that never reaches the operator.
FORWARDED_CAPABILITIES = frozenset((
    "blueprint_v1",
    "blueprint_pause_ghost_v1",
    "blueprint_controller_haptic_v1",
    "blueprint_audio_cue_v1",
    "hand_tracking",
    "body_tracking",
    "motion_trackers",
    "controller",
))
#: Spec digests are diagnostic only; the headset's own are forwarded as-is.
FORWARDED_CAPABILITY_PREFIXES = ("blueprint_v1@sha256:",)


def robot_hello_capabilities(headset: Sequence[str] | None) -> tuple[str, ...]:
    """The ``Hello.capabilities`` every robot receives from the relay.

    ``headset`` is the connected headset's real ``Hello`` capability list
    (``XrSession.stats().peer_capabilities``), or ``None`` while no headset is
    connected. Robots therefore see the operator's actual headset features,
    limited to what the relay carries, never the relay's own spec support.
    """
    if headset is None:
        return BASELINE_CAPABILITIES
    result = list(LINK_CAPABILITIES)
    for capability in headset:
        capability = str(capability)
        if capability in result:
            continue
        if capability in FORWARDED_CAPABILITIES or capability.startswith(FORWARDED_CAPABILITY_PREFIXES):
            result.append(capability)
    return tuple(result)


MAX_COMMAND_BYTES = 1024
MAX_PAYLOAD_BYTES = 64 * 1024 * 1024

TIMED_VIDEO_HEADER = struct.Struct(">QIII7QI")
assert TIMED_VIDEO_HEADER.size == 80


def encode_command(command: str, data: bytes) -> bytes:
    name = command.encode("utf-8")
    return struct.pack("<I", len(name)) + name + struct.pack("<I", len(data)) + data


def _recv_exact(sock: socket.socket, size: int) -> bytes:
    chunks = bytearray()
    while len(chunks) < size:
        chunk = sock.recv(size - len(chunks))
        if not chunk:
            raise ConnectionError("peer closed the connection")
        chunks.extend(chunk)
    return bytes(chunks)


def read_command(sock: socket.socket) -> tuple[str, bytes]:
    (name_len,) = struct.unpack("<I", _recv_exact(sock, 4))
    if name_len > MAX_COMMAND_BYTES:
        raise ValueError(f"command name too long: {name_len}")
    name = _recv_exact(sock, name_len).decode("utf-8")
    (data_len,) = struct.unpack("<I", _recv_exact(sock, 4))
    if data_len > MAX_PAYLOAD_BYTES:
        raise ValueError(f"command payload too large: {data_len}")
    return name, _recv_exact(sock, data_len)


@dataclass(frozen=True)
class TimedNal:
    frame_id: int
    nal: bytes


def read_timed_nal(sock: socket.socket) -> TimedNal:
    fields = TIMED_VIDEO_HEADER.unpack(_recv_exact(sock, TIMED_VIDEO_HEADER.size))
    nal_len = fields[-1]
    if nal_len > MAX_PAYLOAD_BYTES:
        raise ValueError(f"video NAL too large: {nal_len}")
    return TimedNal(frame_id=fields[0], nal=_recv_exact(sock, nal_len))


def encode_timed_nal(frame_id: int, nal: bytes, nal_index: int = 0, nal_count: int = 1) -> bytes:
    """Test/tooling helper: the inverse of :func:`read_timed_nal`."""
    return TIMED_VIDEO_HEADER.pack(frame_id, nal_index, nal_count, 0, 0, 0, 0, 0, 0, 0, 0, len(nal)) + nal


def _payload_offset(nal: bytes) -> int:
    if nal.startswith(b"\x00\x00\x00\x01"):
        return 4
    if nal.startswith(b"\x00\x00\x01"):
        return 3
    return 0


def nal_type(nal: bytes, codec: str) -> int | None:
    offset = _payload_offset(nal)
    if len(nal) <= offset:
        return None
    header = nal[offset]
    if codec == "hevc":
        return (header >> 1) & 0x3F
    return header & 0x1F


def is_param_set(nal: bytes, codec: str) -> bool:
    kind = nal_type(nal, codec)
    if codec == "hevc":
        return kind in (32, 33, 34)  # VPS, SPS, PPS
    return kind in (7, 8)  # SPS, PPS


def is_keyframe(nal: bytes, codec: str) -> bool:
    kind = nal_type(nal, codec)
    if kind is None:
        return False
    if codec == "hevc":
        return 16 <= kind <= 21  # BLA/IDR/CRA IRAP pictures
    return kind == 5


def annex_b(nal: bytes) -> bytes:
    """Ensure a start code so the upstream Annex-B parser can split NALs."""
    return nal if _payload_offset(nal) else b"\x00\x00\x00\x01" + nal
