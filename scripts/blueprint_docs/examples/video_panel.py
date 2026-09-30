from operator_xr import BlueprintComponent

component = BlueprintComponent.video_panel(
    follow_camera=True,
    status_state_binding="rec.state",
    status_text_binding="rec.text",
    system_performance_text_binding="perf.text",
    properties={"distance": 2.5},
)

state = {"rec.state": "error", "rec.text": "REC 00:42", "perf.text": "72 fps · 18 ms"}
