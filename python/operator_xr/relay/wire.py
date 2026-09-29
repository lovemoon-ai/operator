"""Byte-level pieces of the headset-facing protocol the relay speaks downstream.

The relay dials each robot's ``XrSession`` bridge exactly as the headset does,
so these helpers mirror ``teleop-protocol`` (command envelope) and the
``xr-bridge`` timed-video codec. They are deliberately small and pure.
"""

from __future__ import annotations

import socket
import struct
from dataclasses import dataclass

from .._blueprint_spec import SPEC_SHA256

#: Capabilities the relay advertises in ``Hello`` to a robot. It advertises
#: only what it can carry end to end: no capture streams (the robot then sees
#: the documented "unsupported" status) and dedicated telemetry so the bridge
#: does not interleave legacy telemetry on the ctrl socket.
HELLO_CAPABILITIES = (
    "xr_state_v1",
    "blueprint_v1",
    f"blueprint_v1@sha256:{SPEC_SHA256}",
    "dedicated_telemetry_v1",
)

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
