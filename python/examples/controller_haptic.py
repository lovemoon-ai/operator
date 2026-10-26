"""Real peer capability gate and independent feedback, no robot control.

Run with an otherwise idle headset connected to this host. This example never
installs or launches an APK. The wearer must confirm actual tactile feedback.
A 1.x SDK's local schema knowledge does not establish peer support.
"""
from __future__ import annotations

import time
from operator_xr import Blueprint, BlueprintComponent, XrSession

CAPABILITY = "blueprint_controller_haptic_v1"


def supported(stats) -> bool:
    """Stats come from the bridge's current real Hello, cleared on disconnect."""
    return stats.connected and stats.blueprint_supported and CAPABILITY in stats.peer_capabilities


def components(stats):
    if not supported(stats):
        return []  # Keep other components/legacy pause-ghost lines in your app.
    return [BlueprintComponent.controller_haptic(
        f"align.{side}", side=side, pulse_binding=f"align.{side}.pulse",
        amplitude_binding="align.amplitude", duration_ms_binding="align.duration_ms",
    ) for side in ("left", "right")]


def main():
    with XrSession() as session:
        print("Waiting for a peer Hello advertising", CAPABILITY, flush=True)
        while not supported(session.stats()):
            time.sleep(.1)
        initial = session.stats()
        generation = (initial.generation, initial.connection_generation)
        session.blueprint.set_blueprint(Blueprint("haptic.demo", tuple(components(initial))))
        values = {"align.left.pulse": 0, "align.right.pulse": 0,
                  "align.amplitude": .6, "align.duration_ms": 60}
        session.blueprint.update(values)  # Baseline: silent on both sides.
        time.sleep(1)
        for side in ("left", "right", "both"):
            stats = session.stats()
            if not supported(stats) or (stats.generation, stats.connection_generation) != generation:
                print("Connection changed; stopping. Restart to establish a new baseline.")
                return
            for hand in (("left", "right") if side == "both" else (side,)):
                values[f"align.{hand}.pulse"] += 1
            session.blueprint.update(values)
            print("Requested", side, "— wearer confirmation required", flush=True)
            time.sleep(1)


if __name__ == "__main__":
    main()
