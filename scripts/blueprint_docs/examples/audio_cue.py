from operator_xr import BlueprintComponent

# Require current peer Hello blueprint_audio_cue_v1; see python/examples/audio_cue.py.
component = BlueprintComponent.audio_cue(
    "align.sound", pulse_binding="align.pulse", notes_binding="align.notes",
    enabled_binding="align.enabled", volume_binding="align.volume",
)
# Establish silent baseline first. Then update pulse+notes atomically.
state = {"align.pulse": 0, "align.notes": [], "align.enabled": True, "align.volume": 0.7}
# Single: pulse=1, notes=["do"]; four: pulse=2, notes=["do","re","mi","fa"].
# Cancel: pulse=3, notes=[]; deviation: pulse=4, notes=["low"].
# Host mute: align.enabled=False; local mute is owned by headset settings.
