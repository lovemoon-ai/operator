extends RefCounted
## Drops access units that are already too old when they reach the headset.
##
## TCP never loses data: after a Wi-Fi stall or a render hitch it delivers the
## whole backlog in order, and the operator watches seconds-old motion until
## it drains. This gate measures each access unit's age at receive time
## (host `send_ns`, corrected by the ctrl-session clock offset) and drops it
## when it is older than `max_age_ns`. Once it has dropped anything it keeps
## dropping inter frames until a fresh random-access unit arrives, so the
## decoder never sees a broken reference chain. Parameter sets always pass.
##
## Safety: the gate only acts when the owner enabled it for a clock-synced
## source, and never on implausible ages. If it has dropped every unit for
## DISTRUST_AFTER_NS, it assumes the clock offset is wrong and disables itself
## until reset, so a bad sync cannot blank the picture.

const AccessUnitKind = preload("res://addons/live_video/access_unit_kind.gd")

const DEFAULT_MAX_AGE_NS := 150_000_000
const IMPLAUSIBLE_AGE_NS := 10_000_000_000
const DISTRUST_AFTER_NS := 3_000_000_000

var enabled := false
var max_age_ns := DEFAULT_MAX_AGE_NS
var dropped_count := 0
var stale_event_count := 0
var _awaiting_random_access := false
var _stale_since_ns := 0
var _distrusted := false


func reset() -> void:
	_awaiting_random_access = false
	_stale_since_ns = 0
	_distrusted = false


func is_awaiting_random_access() -> bool:
	return _awaiting_random_access


func is_distrusted() -> bool:
	return _distrusted


## Returns true when `access_unit` should be decoded.
func admit(
	access_unit: PackedByteArray,
	send_ns: int,
	receive_ns: int,
	clock_offset_ns: int,
	clock_samples: int,
	codec: String,
) -> bool:
	if not enabled or _distrusted or clock_samples <= 0 or send_ns <= 0 or receive_ns <= 0:
		return true
	var age_ns := receive_ns - (send_ns - clock_offset_ns)
	if age_ns < -IMPLAUSIBLE_AGE_NS or age_ns > IMPLAUSIBLE_AGE_NS:
		return true
	var kind := AccessUnitKind.classify_one(access_unit, codec)
	if kind == AccessUnitKind.PARAMETER_SETS:
		return true
	if age_ns > max_age_ns:
		if not _awaiting_random_access:
			_awaiting_random_access = true
			stale_event_count += 1
		if _stale_since_ns == 0:
			_stale_since_ns = receive_ns
		elif receive_ns - _stale_since_ns > DISTRUST_AFTER_NS:
			_distrusted = true
			_awaiting_random_access = false
			print("[LiveVideo] every frame looked stale for %.1fs; clock offset untrusted, stale-frame drop disabled" % [
				float(DISTRUST_AFTER_NS) / 1_000_000_000.0,
			])
			return true
		dropped_count += 1
		return false
	_stale_since_ns = 0
	if _awaiting_random_access:
		if kind != AccessUnitKind.RANDOM_ACCESS:
			dropped_count += 1
			return false
		_awaiting_random_access = false
	return true
