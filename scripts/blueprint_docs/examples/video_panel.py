from operator_xr import BlueprintComponent

# Declare the status source even when the host sends no video.
# Enable Show system performance on the headset for host control-loop data.
component = BlueprintComponent.video_panel(
    follow_camera=True,
    visible_binding="video.visible",
    status_state_binding="rec.state",
    status_text_binding="rec.text",
    system_performance_text_binding="perf.text",
    properties={"distance": 2.5},
)

# Teleop displays these host values in compact read-only cards sized to their content.
# Short values leave no full-video-width background; long messages wrap.
# Changing video.visible only switches layout; it does not control recording.
state = {
    "video.visible": False,
    "rec.state": "recording",
    "rec.text": "REC 00:42",
    "perf.text": "Control loop 72 Hz · 18 ms",
}
