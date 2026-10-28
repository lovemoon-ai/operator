"""1:N relay: one operator headset, several unmodified ``XrSession`` robots.

Toward the headset the relay is one ordinary ``XrSession`` host; toward every
robot program it is one ordinary headset. Headset-owned control focus decides
which robot receives motion. See ``claw/architecture/multi-robot.md``.
"""

from .links import RobotEndpoint
from .policy import FocusController
from .runtime import Relay, RelayConfig, serve

__all__ = ["FocusController", "Relay", "RelayConfig", "RobotEndpoint", "serve"]
