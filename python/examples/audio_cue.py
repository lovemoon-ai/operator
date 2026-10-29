"""Real Hello-gated audio + independent haptics; never controls a robot.

python python/examples/audio_cue.py [--once]
Use an idle headset and wearer. Reconnect automatically establishes a NEW
silent baseline; --once exits after one demo. No APK install/launch.
"""
from __future__ import annotations
import argparse
import time
from operator_xr import Blueprint, BlueprintComponent, XrSession

CAPABILITY = "blueprint_audio_cue_v1"
HAPTIC = "blueprint_controller_haptic_v1"


def supported(stats):
    return stats.connected and stats.blueprint_supported and CAPABILITY in stats.peer_capabilities


def generation(stats):
    return stats.generation, stats.connection_generation


def components(stats):
    if not supported(stats):
        return []
    result = [BlueprintComponent.audio_cue(
        "sound", pulse_binding="p", notes_binding="notes",
        enabled_binding="enabled", volume_binding="volume")]
    if HAPTIC in stats.peer_capabilities:
        result += [BlueprintComponent.controller_haptic(
            side, side=side, pulse_binding=f"{side}.pulse",
            amplitude=.6, duration_ms=60) for side in ("left", "right")]
    return result


def batches():
    # One atomically submitted list for rapid progress, not four latest-wins updates.
    return [(["do"], True, .7), (["do", "re", "mi", "fa"], True, .7),
            ([], True, .7), (["low"], True, .7), (["fa"], False, .7),
            (["mi"], True, 0.), (["re"], True, .7)]


def main(once=False):
    with XrSession() as session:
        completed = None
        while True:
            initial = session.stats()
            if not supported(initial) or generation(initial) == completed:
                time.sleep(.1)
                continue
            current = generation(initial)
            session.blueprint.set_blueprint(Blueprint("audio.demo", tuple(components(initial))))
            values = {"p": 0, "notes": [], "enabled": True, "volume": .7}
            haptics = HAPTIC in initial.peer_capabilities
            if haptics:
                values.update({"left.pulse": 0, "right.pulse": 0})
            session.blueprint.update(values)  # First valid pulse is SILENT.
            interrupted = False
            for notes, enabled, volume in batches():
                # Check generation during the wait, not only between batches.
                until = time.monotonic() + 1.
                while time.monotonic() < until:
                    stats = session.stats()
                    if not supported(stats) or generation(stats) != current:
                        interrupted = True
                        break
                    time.sleep(.02)
                if interrupted:
                    break
                values.update(p=values["p"] + 1, notes=notes, enabled=enabled, volume=volume)
                if haptics:
                    for side in ("left", "right"):
                        values[f"{side}.pulse"] += 1
                session.blueprint.update(values)
                print("Requested", notes, "enabled", enabled, "volume", volume,
                      "(local headset mute always wins)", flush=True)
            if interrupted:
                print("Connection changed: waiting for Hello and fresh baseline.", flush=True)
                continue
            time.sleep(.5)
            session.blueprint.clear()
            completed = current
            if once:
                return
            print("Demo complete; waiting for reconnect. Ctrl-C exits.", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--once", action="store_true")
    main(parser.parse_args().once)
