extends Node3D
## One channel for the whole BlueprintRuntime. One bounded PCM buffer per batch.
const MAX_TOKEN := 9007199254740991
const RATE := 24000
const NOTE_MS := 80
const GAP_MS := 20
const LATE_MS := 40
const FREQUENCIES := {"do": 523.25, "re": 587.33, "mi": 659.25, "fa": 698.46, "low": 261.63}
var _tokens: Dictionary = {}
var _owner := ""
var _player: AudioStreamPlayer
var _started_ms := 0
var _duration_ms := 0
var muted := false
var playback_allowed: Callable

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.max_polyphony = 1
	add_child(_player)
	set_process(false)

func reset() -> void:
	stop()
	_tokens.clear()

func stop() -> void:
	if is_instance_valid(_player):
		_player.stop()
	_owner = ""
	set_process(false)

func set_muted(value: bool) -> void:
	muted = value
	if muted:
		stop()

func submit(id: String, token: Variant, notes: Variant, enabled: Variant,
		volume: Variant, active: bool, observed_ms: int) -> void:
	# Validate before altering playback or consuming an edge.
	if not enabled is bool or not (volume is int or volume is float):
		return
	if not is_finite(float(volume)) or float(volume) < 0.0 or float(volume) > 1.0:
		return
	if token == null and notes == null:
		if _owner == id and (not active or muted or not _lifecycle_allowed() or not enabled or float(volume) == 0.0):
			stop()
		return
	if not (token is int or token is float) or not is_finite(float(token)):
		return
	if absf(float(token)) > MAX_TOKEN or float(token) != floorf(float(token)):
		return
	if not notes is Array or (notes as Array).size() > 4:
		return
	for note in notes as Array:
		if not note is String or not FREQUENCIES.has(note):
			return
	# Cancel before checking changed, including disable + changed pulse.
	if _owner == id and (not active or muted or not _lifecycle_allowed() or not enabled or float(volume) == 0.0):
		stop()
	if _owner == id and is_instance_valid(_player):
		_player.volume_linear = float(volume) # Parameter update, never a replay.
	var changed: bool = _tokens.has(id) and int(token) != int(_tokens[id])
	_tokens[id] = int(token)
	if not changed:
		return
	if not active or muted or not _lifecycle_allowed() or not enabled or float(volume) == 0.0:
		return
	# Last eligible changed declaration wins globally, even an empty batch.
	stop()
	if (notes as Array).is_empty() or _now_ms() - observed_ms > LATE_MS:
		return
	var stream := synthesize(notes)
	if _now_ms() - observed_ms > LATE_MS:
		return
	_owner = id
	_started_ms = _now_ms()
	_duration_ms = (notes as Array).size() * (NOTE_MS + GAP_MS) - GAP_MS
	_play(stream, float(volume))
	set_process(true)

func _play(stream: AudioStreamWAV, volume: float) -> void:
	if not is_instance_valid(_player):
		return
	_player.stream = stream
	_player.volume_linear = volume
	_player.play()

func _now_ms() -> int:
	return Time.get_ticks_msec()

func _lifecycle_allowed() -> bool:
	return not playback_allowed.is_valid() or bool(playback_allowed.call())

func _process(_delta: float) -> void:
	if not _lifecycle_allowed():
		stop()
		return
	if not is_instance_valid(_player) or not _player.playing:
		stop()
		return
	var elapsed := _now_ms() - _started_ms
	# Observable mixer stall drops remaining audio; never catch up.
	# Mix progress is not a promise about physical DAC/speaker latency.
	var mixed_ms := int(_player.get_playback_position() * 1000.0)
	if elapsed > _duration_ms + LATE_MS or elapsed - mixed_ms > LATE_MS:
		stop()

static func synthesize(notes: Array) -> AudioStreamWAV:
	var duration := notes.size() * (NOTE_MS + GAP_MS) - GAP_MS
	var frames: int = RATE * duration / 1000
	var pcm := PackedByteArray()
	pcm.resize(frames * 2)
	for i in range(frames):
		var ms := float(i) * 1000.0 / RATE
		var index := int(ms / (NOTE_MS + GAP_MS))
		var phase_ms := fmod(ms, NOTE_MS + GAP_MS)
		var sample := 0.0
		if phase_ms < NOTE_MS:
			# 5 ms attack/release avoids clicks; -12 dB peak leaves UI headroom.
			var envelope := minf(1.0, minf(phase_ms / 5.0, (NOTE_MS - phase_ms) / 5.0))
			sample = sin(TAU * float(FREQUENCIES[notes[index]]) * phase_ms / 1000.0) * envelope * 0.25
		pcm.encode_s16(i * 2, int(sample * 32767.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = pcm
	return stream

func _exit_tree() -> void:
	stop()
