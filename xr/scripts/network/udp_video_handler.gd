class_name UdpVideoHandler
extends Node
## UDP receiver for the Operator timed-video stream.
##
## Mirrors the API surface of TcpHandler (`video_frame_received` signal,
## `connect_to_video_stream`/`disconnect_from_robot`) so HostSession can swap
## transports. The payload is the same TimedVideoFrame layout as the TCP path,
## fragmented with the `NLFR` header (see claw/architecture/wire-protocol.md).
##
## Loss model (see claw/architecture/video-transport.md):
## - No retransmit, no FEC. A lost fragment loses its NAL; a lost NAL loses its
##   access unit. Access units are emitted only when complete.
## - After any loss (incomplete access unit, reassembly eviction, or a
##   `frame_id` gap) the handler stops emitting inter frames until the next
##   random-access unit. Decoding P-frames whose references are gone smears
##   the picture until the next IDR anyway; holding the last good frame is
##   the honest failure. Recovery time is therefore bounded by the source GOP.
## - Parameter-set-only access units always pass, so the decoder keeps its
##   configuration while it waits.
## - UDP never traverses `adb reverse`; HostSession only selects it for a
##   non-loopback host and falls back to TCP for `transport: auto` feeds when
##   no datagram arrives.
## - Registration is a "Hello" datagram, repeated every HELLO_REPEAT_SEC as a
##   keepalive; "Bye" on disconnect lets the host stop sending immediately.
## - A receive thread drains the socket continuously; see RX_POLL_USEC.

const XRoboProtocol = preload("res://scripts/network/protocol.gd")
const VideoLatencyTracker = preload("res://scripts/network/video_latency.gd")

signal connected_to_server()
signal disconnected_from_server()
signal connection_failed(reason: String)
signal video_frame_received(packet: Dictionary)

const HELLO_REPEAT_SEC: float = 5.0
## Godot's PacketPeerUDP copies datagrams from the kernel into its own ring
## buffer, and silently drops any datagram that does not fit. The default is
## 64 KiB, which is smaller than one 720p IDR.
const RECV_BUFFER_BYTES: int = 4 * 1024 * 1024
## The kernel socket buffer (not settable from GDScript) only holds about a
## hundred datagrams. If the socket were read once per render tick, a keyframe
## burst larger than that would overflow it between two ticks. A receive
## thread therefore drains the socket every RX_POLL_USEC into `_rx_queue`;
## parsing and reassembly stay on the main thread.
const RX_POLL_USEC: int = 500
## Upper bound on datagrams waiting for the main thread (~10 MB). Beyond it the
## oldest are dropped, and the loss gate then waits for the next keyframe.
const MAX_QUEUED_DATAGRAMS: int = 8192
## Bound the per-tick parse work so a burst cannot stall the render thread;
## the rest stays queued for the next tick.
const MAX_DATAGRAMS_PER_TICK: int = 512

var _udp: PacketPeerUDP = PacketPeerUDP.new()
var _rx_thread: Thread = null
var _rx_mutex := Mutex.new()
var _rx_running := false
var _rx_queue: Array[PackedByteArray] = []
var _tx_queue: Array[PackedByteArray] = []
var _rx_overflow_count: int = 0
var _connected: bool = false
var _host: String = ""
var _port: int = 0
var _codec: String = "h264"
var _hello_timer: Timer
var _last_packet_received_ns: int = 0
var _total_received_bytes: int = 0
var _total_sent_bytes: int = 0

## Fragment reassembly. Key = "frame_id:nal_index", value = Dictionary with
## fragment_count, received_count, fragments (nullable PackedByteArrays by
## index), nal_total_len, started_ns and the NAL's timing metadata.
var _reassembler: Dictionary = {}
const REASSEMBLY_MAX: int = 16
## Drop partial reassemblies older than this. Missing a fragment for longer
## than this on a LAN means it is gone.
const REASSEMBLY_TTL_NS: int = 200_000_000

## Access-unit assembly: NALs of the frame currently being collected.
var _au_frame_id: int = -1
var _au_nal_count: int = 0
var _au_parts: Array[PackedByteArray] = []
## frame_id of the last complete access unit, for gap detection.
var _last_au_frame_id: int = -1
## True until a random-access unit arrives (at start and after every loss).
var _awaiting_random_access: bool = true

var _reassembly_drop_count: int = 0
var _gated_access_unit_count: int = 0
var _loss_event_count: int = 0
var _last_loss_log_ns: int = 0


func _ready() -> void:
	_hello_timer = Timer.new()
	_hello_timer.wait_time = HELLO_REPEAT_SEC
	_hello_timer.one_shot = false
	_hello_timer.autostart = false
	_hello_timer.timeout.connect(_send_hello)
	add_child(_hello_timer)


func _process(_delta: float) -> void:
	if not _connected:
		return
	_rx_mutex.lock()
	var batch := _rx_queue
	_rx_queue = _take_tail(batch, MAX_DATAGRAMS_PER_TICK)
	_rx_mutex.unlock()
	for datagram in batch:
		handle_datagram(datagram)
	_evict_stale_reassemblies()


func _exit_tree() -> void:
	_stop_rx_thread()


## Receive thread: the only code that touches `_udp` while connected.
func _rx_loop() -> void:
	while true:
		_rx_mutex.lock()
		var running := _rx_running
		var outgoing := _tx_queue
		_tx_queue = []
		_rx_mutex.unlock()
		for payload in outgoing:
			_udp.put_packet(payload)
		if not running:
			return
		var incoming: Array[PackedByteArray] = []
		while _udp.get_available_packet_count() > 0 and incoming.size() < MAX_DATAGRAMS_PER_TICK:
			incoming.append(_udp.get_packet())
		if incoming.is_empty():
			OS.delay_usec(RX_POLL_USEC)
			continue
		_rx_mutex.lock()
		_rx_queue.append_array(incoming)
		var excess := _rx_queue.size() - MAX_QUEUED_DATAGRAMS
		if excess > 0:
			# Keep the newest datagrams; stale video is worth less than fresh.
			_rx_queue = _take_tail(_rx_queue, excess)
			_rx_overflow_count += excess
		_rx_mutex.unlock()


## Split `items` at `keep`: truncates `items` to its first `keep` entries and
## returns the rest.
static func _take_tail(items: Array[PackedByteArray], keep: int) -> Array[PackedByteArray]:
	var tail: Array[PackedByteArray] = []
	if items.size() <= keep:
		return tail
	for i in range(keep, items.size()):
		tail.append(items[i])
	items.resize(keep)
	return tail


func _stop_rx_thread() -> void:
	if _rx_thread == null:
		return
	_rx_mutex.lock()
	_rx_running = false
	_rx_mutex.unlock()
	_rx_thread.wait_to_finish()
	_rx_thread = null


## Parse one datagram: a fragmented `NLFR` packet or a legacy single-datagram
## TimedVideoFrame. Public so tests can drive the loss logic without sockets.
func handle_datagram(bytes: PackedByteArray) -> void:
	if bytes.is_empty():
		return
	_total_received_bytes += bytes.size()
	var frag := XRoboProtocol.decode_udp_fragment(bytes)
	if not frag.is_empty():
		if not frag.has("error"):
			_handle_fragment(frag)
		return
	# Legacy non-fragmented path (single datagram = whole NAL).
	var result := XRoboProtocol.decode_timed_video_frame(bytes)
	if result.is_empty() or result.has("error"):
		return
	result.erase("bytes_consumed")
	var now_ns := VideoLatencyTracker.now_ns()
	result["receive_ns"] = now_ns
	_last_packet_received_ns = now_ns
	_accept_nal(result)


func _handle_fragment(frag: Dictionary) -> void:
	var key := "%d:%d" % [frag["frame_id"], frag["nal_index"]]
	var now_ns := VideoLatencyTracker.now_ns()
	var entry: Dictionary = _reassembler.get(key, {})
	if entry.is_empty():
		if _reassembler.size() >= REASSEMBLY_MAX:
			_drop_oldest_reassembly()
		var fragments_arr: Array = []
		fragments_arr.resize(int(frag["fragment_count"]))
		entry = {
			"fragment_count": int(frag["fragment_count"]),
			"received_count": 0,
			"fragments": fragments_arr,
			"nal_total_len": int(frag["nal_total_len"]),
			"started_ns": now_ns,
			"metadata": {
				"frame_id": frag["frame_id"],
				"nal_index": frag["nal_index"],
				"nal_count": frag["nal_count"],
				"pipeline_mode": frag["pipeline_mode"],
				"capture_start_ns": frag["capture_start_ns"],
				"capture_end_ns": frag["capture_end_ns"],
				"encode_start_ns": frag["encode_start_ns"],
				"encode_end_ns": frag["encode_end_ns"],
				"read_wait_ns": frag["read_wait_ns"],
				"parse_ns": frag["parse_ns"],
				"send_ns": frag["send_ns"],
			},
		}
		_reassembler[key] = entry

	if int(entry["fragment_count"]) != int(frag["fragment_count"]):
		_reassembler.erase(key)
		_note_loss("fragment count mismatch")
		return
	var idx: int = frag["fragment_index"]
	var fragments: Array = entry["fragments"]
	if idx < 0 or idx >= fragments.size():
		_reassembler.erase(key)
		_note_loss("fragment index out of range")
		return
	if fragments[idx] != null:
		return  # duplicate
	fragments[idx] = frag["fragment_payload"]
	entry["received_count"] = int(entry["received_count"]) + 1
	if int(entry["received_count"]) >= int(entry["fragment_count"]):
		_finalize_reassembly(key, entry, now_ns)


func _finalize_reassembly(key: String, entry: Dictionary, now_ns: int) -> void:
	_reassembler.erase(key)
	# append_array is a native copy; a per-byte GDScript loop here cost several
	# milliseconds of render-thread time per IDR.
	var nal := PackedByteArray()
	var fragments: Array = entry["fragments"]
	for fragment: Variant in fragments:
		nal.append_array(fragment as PackedByteArray)
	if nal.size() != int(entry["nal_total_len"]):
		_note_loss("reassembled length mismatch")
		return
	var packet: Dictionary = (entry["metadata"] as Dictionary).duplicate()
	packet["nal_data"] = nal
	packet["receive_ns"] = now_ns
	_last_packet_received_ns = now_ns
	_accept_nal(packet)


## Collect NALs into access units; only complete, decodable units leave.
func _accept_nal(packet: Dictionary) -> void:
	var frame_id := int(packet.get("frame_id", 0))
	var nal_index := int(packet.get("nal_index", 0))
	var nal_count := maxi(1, int(packet.get("nal_count", 1)))
	var nal: PackedByteArray = packet.get("nal_data", PackedByteArray())
	if nal_index == 0:
		if not _au_parts.is_empty():
			_note_loss("incomplete access unit")
		_au_parts.clear()
		_au_frame_id = frame_id
		_au_nal_count = nal_count
	elif (
		frame_id != _au_frame_id
		or nal_count != _au_nal_count
		or nal_index != _au_parts.size()
	):
		_au_parts.clear()
		_au_frame_id = -1
		_note_loss("missing NAL")
		return
	_au_parts.append(nal)
	if _au_parts.size() < _au_nal_count:
		return
	var parts := _au_parts
	_au_parts = []
	_au_frame_id = -1
	_complete_access_unit(parts, packet)


func _complete_access_unit(parts: Array[PackedByteArray], last_packet: Dictionary) -> void:
	var frame_id := int(last_packet.get("frame_id", 0))
	# frame_id 0 is both the source's first unit and the host's SPS/PPS
	# priming unit; neither is part of a continuity check.
	if _last_au_frame_id > 0 and frame_id > 0 and frame_id != _last_au_frame_id + 1:
		_note_loss("frame gap %d -> %d" % [_last_au_frame_id, frame_id])
	if frame_id > 0:
		_last_au_frame_id = frame_id

	var kind := classify_access_unit(parts, _codec)
	if kind == AU_RANDOM_ACCESS:
		_awaiting_random_access = false
	elif _awaiting_random_access and kind != AU_PARAMETER_SETS:
		_gated_access_unit_count += 1
		return

	var access_unit: PackedByteArray
	if parts.size() == 1:
		access_unit = parts[0]
	else:
		access_unit = PackedByteArray()
		for part in parts:
			access_unit.append_array(part)
	var packet := last_packet.duplicate()
	packet["nal_index"] = 0
	packet["nal_count"] = 1
	packet["nal_data"] = access_unit
	video_frame_received.emit(packet)


func _note_loss(reason: String) -> void:
	if _awaiting_random_access:
		return
	_awaiting_random_access = true
	_loss_event_count += 1
	var now_ns := VideoLatencyTracker.now_ns()
	if now_ns - _last_loss_log_ns >= 1_000_000_000:
		_last_loss_log_ns = now_ns
		print("[UdpVideoHandler] %s; holding until next keyframe (loss events=%d)" % [
			reason, _loss_event_count,
		])


const AU_INTER := 0
const AU_RANDOM_ACCESS := 1
const AU_PARAMETER_SETS := 2
## Only the leading non-VCL NALs of a part are scanned for further start codes;
## parameter sets and SEI are small, so an IDR slice header follows within this.
const NAL_SCAN_LIMIT := 1024


## Classify an access unit by NAL headers, reading only the leading bytes of
## each part (never the whole slice payload).
static func classify_access_unit(parts: Array[PackedByteArray], codec: String) -> int:
	var hevc := codec == "hevc"
	var saw_vcl := false
	var saw_param := false
	for part in parts:
		var limit := mini(part.size(), NAL_SCAN_LIMIT)
		var i := 0
		while i + 3 < limit:
			if part[i] != 0 or part[i + 1] != 0:
				i += 1
				continue
			var header := -1
			if part[i + 2] == 1:
				header = i + 3
			elif part[i + 2] == 0 and part[i + 3] == 1:
				header = i + 4
			if header < 0 or header >= part.size():
				i += 1
				continue
			var nal_type: int = ((part[header] >> 1) & 0x3F) if hevc else (part[header] & 0x1F)
			if hevc:
				if nal_type >= 16 and nal_type <= 21:
					return AU_RANDOM_ACCESS
				if nal_type <= 31:
					saw_vcl = true
					break
				if nal_type >= 32 and nal_type <= 34:
					saw_param = true
			else:
				if nal_type == 5:
					return AU_RANDOM_ACCESS
				if nal_type >= 1 and nal_type <= 4:
					saw_vcl = true
					break
				if nal_type == 7 or nal_type == 8:
					saw_param = true
			i = header + 1
	if saw_param and not saw_vcl:
		return AU_PARAMETER_SETS
	return AU_INTER


func set_codec(codec: String) -> void:
	var normalized := codec.to_lower()
	_codec = "hevc" if normalized == "hevc" or normalized == "h265" else "h264"


## Reassembly evictions, receive-queue overflows, and inter frames held back
## while waiting for a keyframe. LiveVideoView adds this to the HUD drop counter.
func get_drop_count() -> int:
	return _reassembly_drop_count + _rx_overflow_count + _gated_access_unit_count


func get_loss_event_count() -> int:
	return _loss_event_count


func is_awaiting_random_access() -> bool:
	return _awaiting_random_access


func get_last_packet_received_ns() -> int:
	return _last_packet_received_ns


func get_total_received_bytes() -> int:
	return _total_received_bytes


func get_total_sent_bytes() -> int:
	return _total_sent_bytes


func _evict_stale_reassemblies() -> void:
	if _reassembler.is_empty():
		return
	var now_ns := VideoLatencyTracker.now_ns()
	var to_drop: Array = []
	for key: Variant in _reassembler.keys():
		var entry: Dictionary = _reassembler[key]
		if now_ns - int(entry["started_ns"]) > REASSEMBLY_TTL_NS:
			to_drop.append(key)
	for key: Variant in to_drop:
		_reassembler.erase(key)
		_reassembly_drop_count += 1
	if not to_drop.is_empty():
		_note_loss("fragment timeout")


func _drop_oldest_reassembly() -> void:
	var oldest_key: String = ""
	var oldest_ns: int = 0x7FFFFFFFFFFFFFFF
	for key: Variant in _reassembler.keys():
		var entry: Dictionary = _reassembler[key]
		if int(entry["started_ns"]) < oldest_ns:
			oldest_ns = int(entry["started_ns"])
			oldest_key = str(key)
	if not oldest_key.is_empty():
		_reassembler.erase(oldest_key)
		_reassembly_drop_count += 1
		_note_loss("reassembly overflow")


func _reset_stream_state() -> void:
	_reassembler.clear()
	_au_parts.clear()
	_au_frame_id = -1
	_au_nal_count = 0
	_last_au_frame_id = -1
	_awaiting_random_access = true


## Bind a local UDP socket and register with the host (host:port).
func connect_to_video_stream(host: String, port: int) -> void:
	disconnect_from_robot()
	_host = host
	_port = port
	_reset_stream_state()
	var err := _udp.bind(0, "*", RECV_BUFFER_BYTES)
	if err != OK:
		connection_failed.emit("UDP bind failed: %d" % err)
		return
	var dest_err := _udp.set_dest_address(host, port)
	if dest_err != OK:
		connection_failed.emit("UDP set_dest failed: %d" % dest_err)
		_udp.close()
		return
	_connected = true
	_rx_mutex.lock()
	_rx_queue.clear()
	_tx_queue.clear()
	_rx_running = true
	_rx_mutex.unlock()
	_rx_thread = Thread.new()
	_rx_thread.start(_rx_loop)
	if _hello_timer:
		_hello_timer.start()
	_send_hello()
	print("[UdpVideoHandler] Bound, registering with %s:%d" % [host, port])
	connected_to_server.emit()


func disconnect_from_robot() -> void:
	if not _connected:
		return
	_send_datagram("Bye".to_utf8_buffer())
	if _hello_timer:
		_hello_timer.stop()
	# The thread flushes the queued Bye before it exits.
	_stop_rx_thread()
	_udp.close()
	_connected = false
	_rx_queue.clear()
	_reset_stream_state()
	disconnected_from_server.emit()


func is_connected_to_robot() -> bool:
	return _connected


func get_host() -> String:
	return _host


func get_port() -> int:
	return _port


func _send_hello() -> void:
	_send_datagram("Hello".to_utf8_buffer())


## Sends go through the receive thread so `_udp` is never used concurrently.
func _send_datagram(payload: PackedByteArray) -> void:
	if not _connected:
		return
	_rx_mutex.lock()
	_tx_queue.append(payload)
	_rx_mutex.unlock()
	_total_sent_bytes += payload.size()
