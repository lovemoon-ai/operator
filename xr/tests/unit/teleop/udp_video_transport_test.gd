extends RefCounted
## UDP timed-video loss handling and TCP/UDP transport selection.

const CASE_ID := "teleop.udp_video_transport"
const UdpVideoHandlerScript = preload("res://scripts/network/udp_video_handler.gd")
const HostSessionScript = preload("res://scripts/session/host_session.gd")


class FakeVideoHandler:
	extends Node
	var connects: Array[Dictionary] = []
	var codecs: Array[String] = []
	var connected := false
	var host_name := ""
	var port_number := 0
	var received_bytes := 0

	func connect_to_video_stream(host: String, port: int) -> void:
		connects.append({"host": host, "port": port})
		connected = true
		host_name = host
		port_number = port

	func disconnect_from_robot() -> void:
		connected = false

	func is_connected_to_robot() -> bool:
		return connected

	func get_host() -> String:
		return host_name

	func get_port() -> int:
		return port_number

	func get_total_received_bytes() -> int:
		return received_bytes

	func set_codec(codec: String) -> void:
		codecs.append(codec)


class Sink:
	extends RefCounted
	var packets: Array[Dictionary] = []

	func on_packet(packet: Dictionary) -> void:
		packets.append(packet)


static func _put_u32(buf: PackedByteArray, value: int) -> void:
	for shift: int in [24, 16, 8, 0]:
		buf.append((value >> shift) & 0xFF)


static func _put_u64(buf: PackedByteArray, value: int) -> void:
	for shift: int in [56, 48, 40, 32, 24, 16, 8, 0]:
		buf.append((value >> shift) & 0xFF)


static func _timed_header(frame_id: int, nal_index: int, nal_count: int, nal_len: int) -> PackedByteArray:
	var buf := PackedByteArray()
	_put_u64(buf, frame_id)
	_put_u32(buf, nal_index)
	_put_u32(buf, nal_count)
	_put_u32(buf, 0)
	for _i in 7:
		_put_u64(buf, 0)
	_put_u32(buf, nal_len)
	return buf


## One legacy single-datagram NAL.
static func _single(frame_id: int, nal_index: int, nal_count: int, nal: PackedByteArray) -> PackedByteArray:
	var buf := _timed_header(frame_id, nal_index, nal_count, nal.size())
	buf.append_array(nal)
	return buf


## NLFR fragments of one NAL, `size` payload bytes each.
static func _fragments(
	frame_id: int, nal_index: int, nal_count: int, nal: PackedByteArray, size: int
) -> Array[PackedByteArray]:
	var out: Array[PackedByteArray] = []
	var count := int(ceil(float(nal.size()) / float(size)))
	for i in count:
		var buf := PackedByteArray("NLFR".to_ascii_buffer())
		buf.append(1)
		buf.append(0)
		buf.append((i >> 8) & 0xFF)
		buf.append(i & 0xFF)
		buf.append((count >> 8) & 0xFF)
		buf.append(count & 0xFF)
		_put_u64(buf, frame_id)
		buf.append_array(_timed_header(frame_id, nal_index, nal_count, nal.size()))
		buf.append_array(nal.slice(i * size, mini((i + 1) * size, nal.size())))
		out.append(buf)
	return out


static func _nal(header: Array, payload_size: int = 4) -> PackedByteArray:
	var nal := PackedByteArray([0, 0, 0, 1])
	for b: int in header:
		nal.append(b)
	for i in payload_size:
		nal.append((i * 7 + 3) & 0xFF)
	return nal


func run(_ctx: Dictionary, t: OperatorTestAssertions) -> void:
	_check_loss_gating(t)
	_check_fragment_reassembly(t)
	_check_hevc_classification(t)
	_check_transport_selection(t)
	_check_auto_fallback(t)


func _check_loss_gating(t: OperatorTestAssertions) -> void:
	var handler = UdpVideoHandlerScript.new()
	var sink := Sink.new()
	handler.video_frame_received.connect(sink.on_packet)
	var sps := _nal([0x67, 0x42])
	var pps := _nal([0x68, 0xCE])
	var idr := _nal([0x65, 0x88], 64)
	var p := _nal([0x41, 0x9A], 16)

	handler.handle_datagram(_single(3, 0, 1, p))
	t.eq(sink.packets.size(), 0, "an inter frame before the first keyframe is held back")
	handler.handle_datagram(_single(0, 0, 2, sps))
	handler.handle_datagram(_single(0, 1, 2, pps))
	t.eq(sink.packets.size(), 1, "the parameter-set priming unit passes while waiting")
	handler.handle_datagram(_single(5, 0, 3, sps))
	handler.handle_datagram(_single(5, 1, 3, pps))
	handler.handle_datagram(_single(5, 2, 3, idr))
	t.eq(sink.packets.size(), 2, "a complete IDR access unit opens the stream")
	var au: Dictionary = sink.packets.back()
	var expected := PackedByteArray()
	expected.append_array(sps)
	expected.append_array(pps)
	expected.append_array(idr)
	t.eq(au.get("nal_data"), expected, "multi-NAL access units are emitted concatenated")
	t.eq(int(au.get("nal_count")), 1, "emitted access units are single packets")
	t.eq(int(au.get("frame_id")), 5, "frame metadata is preserved")
	handler.handle_datagram(_single(6, 0, 1, p))
	t.eq(sink.packets.size(), 3, "consecutive inter frames flow")
	t.is_false(handler.is_awaiting_random_access(), "no loss so far")

	# A missing frame (7) breaks the reference chain.
	handler.handle_datagram(_single(8, 0, 1, p))
	handler.handle_datagram(_single(9, 0, 1, p))
	t.eq(sink.packets.size(), 3, "inter frames after a frame_id gap are held back")
	t.eq(handler.get_loss_event_count(), 1, "the gap is one loss event")
	handler.handle_datagram(_single(10, 0, 1, idr))
	handler.handle_datagram(_single(11, 0, 1, p))
	t.eq(sink.packets.size(), 5, "the next keyframe resumes the stream")

	# An access unit missing one of its NALs.
	handler.handle_datagram(_single(12, 0, 2, p))
	handler.handle_datagram(_single(13, 0, 1, p))
	t.eq(sink.packets.size(), 5, "an incomplete access unit and its successor are not emitted")
	t.eq(handler.get_loss_event_count(), 2, "the incomplete unit is a loss event")
	t.ne(handler.get_drop_count(), 0, "held-back units are reported as drops")
	handler.handle_datagram(_single(14, 0, 1, idr))
	t.eq(sink.packets.size(), 6, "recovery on the following keyframe")
	handler.free()


func _check_fragment_reassembly(t: OperatorTestAssertions) -> void:
	var handler = UdpVideoHandlerScript.new()
	var sink := Sink.new()
	handler.video_frame_received.connect(sink.on_packet)
	var idr := _nal([0x65, 0x88], 3000)
	var p := _nal([0x41, 0x9A], 20)

	var frags := _fragments(20, 0, 1, idr, 1200)
	t.eq(frags.size(), 3, "test IDR spans three fragments")
	handler.handle_datagram(frags[2])
	handler.handle_datagram(frags[0])
	handler.handle_datagram(frags[1])
	t.eq(sink.packets.size(), 1, "out-of-order fragments reassemble")
	t.eq((sink.packets[0] as Dictionary).get("nal_data"), idr, "reassembled bytes match")

	# Lose the middle fragment of the next keyframe.
	var next_idr := _fragments(21, 0, 1, idr, 1200)
	handler.handle_datagram(next_idr[0])
	handler.handle_datagram(next_idr[2])
	handler.handle_datagram(_single(22, 0, 1, p))
	t.eq(sink.packets.size(), 1, "frames after a lost fragment are held back")
	t.is_true(handler.is_awaiting_random_access(), "fragment loss waits for a keyframe")
	for f in _fragments(23, 0, 1, idr, 1200):
		handler.handle_datagram(f)
	t.eq(sink.packets.size(), 2, "a later complete keyframe recovers")
	handler.free()

	# Receive-queue split used between the socket thread and the main thread.
	var items: Array[PackedByteArray] = [
		PackedByteArray([1]), PackedByteArray([2]), PackedByteArray([3]),
	]
	var tail: Array[PackedByteArray] = UdpVideoHandlerScript._take_tail(items, 1)
	t.eq(items.size(), 1, "the head keeps the requested count")
	t.eq(tail.size(), 2, "the tail holds the rest")
	t.eq(tail[0] if not tail.is_empty() else PackedByteArray(), PackedByteArray([2]),
		"order is preserved")
	t.eq(UdpVideoHandlerScript._take_tail(items, 4).size(), 0, "a short queue has no tail")


func _check_hevc_classification(t: OperatorTestAssertions) -> void:
	var idr_w_radl: Array[PackedByteArray] = [_nal([0x26, 0x01])]
	var trail: Array[PackedByteArray] = [_nal([0x02, 0x01])]
	var params: Array[PackedByteArray] = [_nal([0x40, 0x01]), _nal([0x42, 0x01]), _nal([0x44, 0x01])]
	t.eq(UdpVideoHandlerScript.classify_access_unit(idr_w_radl, "hevc"),
		UdpVideoHandlerScript.AU_RANDOM_ACCESS, "HEVC IDR_W_RADL is random access")
	t.eq(UdpVideoHandlerScript.classify_access_unit(trail, "hevc"),
		UdpVideoHandlerScript.AU_INTER, "HEVC TRAIL_R is an inter frame")
	t.eq(UdpVideoHandlerScript.classify_access_unit(params, "hevc"),
		UdpVideoHandlerScript.AU_PARAMETER_SETS, "HEVC VPS/SPS/PPS is a parameter-set unit")
	# One blob carrying SPS, PPS and the IDR slice (command sources may do this).
	var blob := _nal([0x67, 0x42])
	blob.append_array(_nal([0x68, 0xCE]))
	blob.append_array(_nal([0x65, 0x88], 5000))
	var blob_parts: Array[PackedByteArray] = [blob]
	t.eq(UdpVideoHandlerScript.classify_access_unit(blob_parts, "h264"),
		UdpVideoHandlerScript.AU_RANDOM_ACCESS, "an IDR behind in-band parameter sets is found")


func _check_transport_selection(t: OperatorTestAssertions) -> void:
	var auto_feed := {"port": 12345, "udp_port": 12346, "transport": "auto"}
	var udp_feed := {"port": 12345, "udp_port": 12346, "transport": "udp"}
	t.eq(HostSessionScript.select_video_transport({"port": 12345}), "tcp", "tcp is the default")
	t.eq(HostSessionScript.select_video_transport(auto_feed, "192.168.1.5"), "udp",
		"auto prefers UDP on a LAN host")
	t.eq(HostSessionScript.select_video_transport(auto_feed, "127.0.0.1"), "tcp",
		"auto uses TCP through adb reverse")
	t.eq(HostSessionScript.select_video_transport(auto_feed, "192.168.1.5", true), "tcp",
		"auto stays on TCP after a fallback")
	t.eq(HostSessionScript.select_video_transport(udp_feed, "127.0.0.1"), "udp",
		"explicit udp is strict")
	t.eq(HostSessionScript.select_video_transport({"port": 12345, "transport": "auto"}, "10.0.0.2"),
		"tcp", "auto without a UDP port is TCP")


func _check_auto_fallback(t: OperatorTestAssertions) -> void:
	var session = HostSessionScript.new()
	var tcp := FakeVideoHandler.new()
	var udp := FakeVideoHandler.new()
	session.video_tcp_handler = tcp
	session.video_udp_handler = udp
	session._last_video_feed = {
		"port": 12345, "udp_port": 12346, "transport": "auto", "codec": "hevc",
	}
	session.connect_video("192.168.1.5", 63901)
	t.eq(udp.connects.size(), 1, "auto connects UDP first")
	t.eq(udp.codecs.size(), 1, "the UDP handler is configured once")
	t.eq(udp.codecs[0] if not udp.codecs.is_empty() else "", "hevc", "the feed codec reaches the UDP handler")
	t.eq(session.active_video_transport, "udp", "UDP is active")
	session._tick_udp_auto_probe(1.0)
	udp.received_bytes = 1200
	session._tick_udp_auto_probe(5.0)
	t.eq(tcp.connects.size(), 0, "a UDP stream that delivers data stays on UDP")

	# A silent UDP stream falls back to TCP and stays there.
	session.connect_video("192.168.1.6", 63901)
	t.eq(udp.connects.size(), 2, "new host reconnects UDP")
	session._tick_udp_auto_probe(2.0)
	t.eq(tcp.connects.size(), 0, "still probing")
	session._tick_udp_auto_probe(1.5)
	t.eq(tcp.connects.size(), 1, "silent UDP falls back to TCP")
	t.eq(tcp.connects[0], {"host": "192.168.1.6", "port": 12345}, "fallback dials the feed TCP port")
	t.eq(session.active_video_transport, "tcp", "TCP is active after fallback")
	t.is_false(udp.connected, "UDP is closed after fallback")
	tcp.connected = false
	session.connect_video("192.168.1.6", 63901)
	t.eq(udp.connects.size(), 2, "the fallback is sticky for the session")
	tcp.free()
	udp.free()
	session.free()
