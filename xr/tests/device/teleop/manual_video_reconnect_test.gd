extends RefCounted
## Run on the target headset with status_live_host.py --with-video --video-size 1280x720.
const CASE_ID := "teleop.manual_video_reconnect"
const LiveVideoTest = preload("res://tests/device/teleop/status_live_video_test.gd")


func run(ctx: Dictionary, t: OperatorTestAssertions) -> void:
	await LiveVideoTest.new().run_manual(ctx, t)
