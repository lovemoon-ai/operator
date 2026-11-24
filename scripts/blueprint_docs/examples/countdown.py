from operator_xr import BlueprintComponent

# Include only when the current peer Hello advertises blueprint_hand_ops_v1.
component = BlueprintComponent.countdown(
    "rec.countdown", active_binding="cd.active", remaining_ms_binding="cd.remaining_ms",
    sample_binding="cd.sample", total_ms_binding="cd.total_ms", text_binding="cd.text",
    cancel_hint_binding="cd.hint", outcome_binding="cd.outcome",
    outcome_text_binding="cd.outcome_text",
)

# At >= 10 Hz while counting: remaining_ms = max(0, deadline - now) on the
# host clock, with a new sample token every time.
state = {"cd.active": True, "cd.remaining_ms": 1800, "cd.total_ms": 3000,
         "cd.sample": 17, "cd.text": "Start recording", "cd.hint": "Press again to cancel"}
# When done: {"cd.active": False, "cd.outcome": "started",
#             "cd.outcome_text": "Recording", "cd.sample": 18}
