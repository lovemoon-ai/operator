"""Host-only protocol conformance. This is NOT a headset/robot device test."""
import json
import os
import socket
import sys
import threading
from dataclasses import asdict
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'python/tests'))
from test_native_lifecycle import (
    NativeLifecycleTests, _config, _connect_fake_headset, _frame, _send_frame,
    _wait_until, _recv_named, _wait_for_socket_close,
)
from test_capture import NativeCaptureStreamsTests
from operator_xr.session import XrSession
import operator_xr.session as session_module
from operator_xr.blueprint import Blueprint, BlueprintComponent
from operator_xr._blueprint_spec import SPEC_CAPABILITY
from rpc_native import RpcNative

# Each class inherits the exact existing wire peers and assertions. Parametrize
# by subclass because unittest cannot consume parametrized pytest fixtures.
class RustLifecycleTests(NativeLifecycleTests): binding = 'rust'
class CppLifecycleTests(NativeLifecycleTests): binding = 'cpp'
class RustCaptureTests(NativeCaptureStreamsTests): binding = 'rust'
class CppCaptureTests(NativeCaptureStreamsTests): binding = 'cpp'

@pytest.fixture(autouse=True)
def binding(request, monkeypatch):
    selected = getattr(request.cls, 'binding', None) or getattr(request, 'param', 'python')
    created = []
    if selected != 'python':
        executable = os.environ.get('OPERATOR_RUST_DRIVER', str(ROOT / 'rust/target/debug/examples/session_driver')) if selected == 'rust' else os.environ['OPERATOR_CPP_DRIVER']
        class Native(RpcNative):
            def __init__(self, **config):
                super().__init__(**config)
                created.append(self)
        Native.executable = executable
        monkeypatch.setattr(session_module, '_NativeSession', Native)
    yield
    for native in created:
        native.dispose()

@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_short_press_overflow_atomic_frame_and_generation(binding):
    config = _config()
    with XrSession(config) as session:
        peer, _ = _connect_fake_headset(config.pose_port)
        def frame(number, value):
            data = _frame(number)
            data['head'] = {'valid': number == 1, 'position': [1,2,3], 'rotation':[0,0,0,1], 'sample_timestamp_ns': 77}
            data['controllers'] = {'left': {'input': {'sample_timestamp_ns': number * 100, 'values': {'ax_button': value}}}}
            return data
        try:
            # Both edges arrive while the control loop does not read latest.
            for i, value in [(1,0),(2,1),(3,0)]: _send_frame(peer, 'XrStateFrame', frame(i,value))
            assert _wait_until(lambda: session.stats().frames_received == 3)
            latest = session.latest()
            assert latest.frame_id == 3 and not latest.head.valid
            assert latest.head.position == (1,2,3) and latest.head.rotation == (0,0,0,1)
            assert [session.poll_input_event(0).pressed for _ in range(2)] == [True, False]
            assert session.poll_input_event(0) is None
            snapshot = session.wait_snapshot(0,0)
            assert snapshot.connected and snapshot.received_timestamp_ns > 0
            cursor = snapshot.receive_sequence
            for i in range(4,304): _send_frame(peer, 'XrStateFrame', frame(i, i % 2))
            assert _wait_until(lambda: session.stats().frames_received == 303)
            assert session.stats().input_events_dropped == 43  # first sample remains false
            edges = []
            while (event := session.poll_input_event(0)) is not None: edges.append(event)
            assert len(edges) == 256
            assert all(a.receive_sequence < b.receive_sequence for a,b in zip(edges,edges[1:]))
            peer.close()
            assert _wait_until(lambda: not session.stats().connected)
            assert not session.wait_snapshot(cursor,0).connected
            peer, _ = _connect_fake_headset(config.pose_port)
            _send_frame(peer, 'XrStateFrame', frame(303,1))  # same headset ID as previous connection
            new = session.wait_snapshot(303,1)
            assert new is not None and new.connection_generation == 2 and new.frame.frame_id == 303
        finally: peer.close()
        session.close()
        session.start()
        assert session.latest() is None and session.stats().generation == 2
        session.close()
        # Ports are actually released after close returns.
        for port in [config.pose_port, config.telemetry_port]:
            with socket.socket() as probe:
                probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                probe.bind(('0.0.0.0', port))

@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_blueprint_bounded_queue_dedup_and_revision(binding):
    config = _config()
    with XrSession(config) as session:
        bp = Blueprint(blueprint_id='conformance', components=(BlueprintComponent.palm_menu('button', title='Button', action='press', value_binding='pressed'),))
        session.blueprint.set_blueprint(bp)
        peer, _ = _connect_fake_headset(config.pose_port, ['xr_state_v1','blueprint_v1',SPEC_CAPABILITY])
        try:
            _recv_named(peer, 'Blueprint')
            event = {'schema':'operator.blueprint_event.v1','blueprint_id':'conformance','blueprint_revision':1,
                     'sequence':1,'timestamp_ns':5,'component_id':'button','action':'press','value':True}
            for sequence in list(range(1,301)) + [300]:
                _send_frame(peer,'BlueprintEvent', dict(event,sequence=sequence))
            # A final XR frame is a barrier on the same ordered wire stream.
            _send_frame(peer,'XrStateFrame',_frame(1))
            assert _wait_until(lambda: session.stats().frames_received == 1)
            assert session.stats().blueprint_events_dropped == 44
            assert session.stats().blueprint_events_duplicates == 1
            events = []
            while (e := session.blueprint.poll_event(0)) is not None: events.append(e.sequence)
            assert events == list(range(45,301))
            session.blueprint.clear()
            assert session.blueprint.poll_event(0) is None
        finally: peer.close()

@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_close_wakes_all_public_waiters_and_partial_start_rollback(binding):
    config = _config()
    with socket.socket() as occupied:
        occupied.bind(('0.0.0.0',config.telemetry_port)); occupied.listen()
        session = XrSession(config)
        with pytest.raises(RuntimeError): session.start()
        with socket.socket() as probe: probe.bind(('0.0.0.0',config.pose_port))
    session.start()
    waiters = [threading.Thread(target=lambda: session.wait_next(timeout=None)),
               threading.Thread(target=lambda: session.wait_snapshot(timeout=None)),
               threading.Thread(target=lambda: session.poll_input_event(timeout=None)),
               threading.Thread(target=lambda: session.blueprint.poll_event(timeout=None))]
    for waiter in waiters: waiter.start()
    session.close()
    for waiter in waiters:
        waiter.join(3)
        assert not waiter.is_alive()

@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_media_up_down_payload_and_shutdown(binding):
    from dataclasses import replace
    from test_capture import _capture
    from test_native_lifecycle import _tcp_port
    from operator_xr import MediaFrame
    from operator_xr.live_feed.protocol import pack_frame, read_frame
    config = replace(_config(), capture_streams=_capture(), media_up_port=_tcp_port(), media_down_port=_tcp_port())
    with XrSession(config) as session:
        ctrl, desc = _connect_fake_headset(config.pose_port, ['xr_state_v1','capture_streams_v1'])
        token = desc['media']['auth_token']
        up = socket.create_connection(('127.0.0.1', desc['media']['push_port']), timeout=2)
        down = socket.create_connection(('127.0.0.1', desc['media']['result_port']), timeout=2)
        try:
            start = json.dumps({'auth_token': token}).encode()
            up.sendall(pack_frame(1,0,11,0,start))
            assert session.poll_media_frame(1) == MediaFrame(1,0,11,0,start)
            payload = bytes(range(256))
            up.sendall(pack_frame(3,1,123456789,15,payload))
            assert session.poll_media_frame(1) == MediaFrame(3,1,123456789,15,payload)
            up.sendall(pack_frame(3,0,123456790,0,b''))
            assert session.poll_media_frame(1) == MediaFrame(3,0,123456790,0,b'')
            down.sendall(pack_frame(100,0,0,0,json.dumps({'schema':'operator.result_hello.v1','auth_token':token}).encode()))
            assert read_frame(down).frame_type == 102
            session.send_media_down_frame(MediaFrame(110,2,42,43,payload))
            returned = read_frame(down)
            assert (returned.frame_type,returned.flags,returned.pts_ns,returned.duration_ns,returned.payload) == (110,2,42,43,payload)
            waiting = threading.Thread(target=lambda: session.poll_media_frame(None))
            waiting.start(); session.close(); waiting.join(3)
            assert not waiting.is_alive()
            assert _wait_for_socket_close(up) and _wait_for_socket_close(down)
        finally: up.close(); down.close(); ctrl.close()

@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_video_source_relay_and_cleanup(binding, tmp_path):
    from dataclasses import replace
    from test_native_lifecycle import _tcp_port, _recv_exact
    from operator_xr import VideoFeedConfig
    import struct
    # Deliberately tiny wire NALs: relay test, not decoder or camera coverage.
    nals = [bytes.fromhex(v) for v in ['000000016742c01e','0000000168ce3880','0000000165888011']]
    pidfile = tmp_path / 'source.pid'
    program = f"import os,time; open({str(pidfile)!r},'w').write(str(os.getpid())); data={b''.join(nals)!r};\nwhile True: os.write(1,data); time.sleep(0.02)"
    feed = VideoFeedConfig(name='wire', tcp_port=_tcp_port(), command=(sys.executable,'-u','-c',program))
    with XrSession(replace(_config(), video_feeds=(feed,))) as session:
        video = socket.create_connection(('127.0.0.1',feed.tcp_port), timeout=2)
        try:
            received = []
            for _ in range(12):
                header = _recv_exact(video,80)
                received.append(_recv_exact(video,struct.unpack('>I',header[76:80])[0]))
                if all(nal in received for nal in nals): break
            assert all(nal in received for nal in nals)
        finally: video.close()
    pid = int(pidfile.read_text())
    assert _wait_until(lambda: not Path(f'/proc/{pid}').exists()), 'source process leaked after close'


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_event_envelope_metadata_and_async_snapshot(binding):
    import asyncio
    config = _config()
    with XrSession(config) as session:
        assert session.poll_blueprint_event_envelope(0) is None
        bp = Blueprint(blueprint_id='envelope', components=(BlueprintComponent.palm_menu('button', title='Button', action='press', value_binding='pressed'),))
        session.blueprint.set_blueprint(bp)
        peer, _ = _connect_fake_headset(config.pose_port, ['xr_state_v1', 'blueprint_v1', SPEC_CAPABILITY])
        try:
            _recv_named(peer, 'Blueprint')
            event = {'schema':'operator.blueprint_event.v1','blueprint_id':'envelope','blueprint_revision':1,
                     'sequence':7,'timestamp_ns':91,'component_id':'button','action':'press','value':True}
            _send_frame(peer, 'BlueprintEvent', event)
            envelope = session.poll_blueprint_event_envelope(1)
            assert envelope['event'] == event
            assert envelope['generation'] == 1 and envelope['connection_generation'] == 1
            assert envelope['received_timestamp_ns'] > 0
            assert session.poll_blueprint_event_envelope(0) is None
            _send_frame(peer, 'XrStateFrame', _frame(42))
            snap = asyncio.run(session.wait_snapshot_async(0, 1))
            assert snap.frame.frame_id == 42 and snap.connected
            assert asyncio.run(session.wait_snapshot_async(snap.receive_sequence, 0)) is None
        finally:
            peer.close()
    assert session.poll_blueprint_event_envelope(None) is None
    with pytest.raises(ValueError): session.poll_blueprint_event_envelope(-2)


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_input_context_chords_and_whole_batch_loss(binding):
    from collections import defaultdict
    config = _config()
    def sample(number, grip, buttons):
        frame = _frame(number)
        frame['controllers'] = {
            'left': {'pose': {'valid': False}, 'input': {'sample_timestamp_ns': 101 + number,
                'values': {'grip': grip, 'trigger': .3, 'primary_x': -.2, 'primary_y': .7,
                           'ax_button': int('x' in buttons), 'by_button': int('y' in buttons)}}},
            'right': {'pose': {'valid': True}, 'input': {'sample_timestamp_ns': 201 + number,
                'values': {'ax_button': int('a' in buttons), 'by_button': int('b' in buttons)}}}}
        return frame
    def drain(session):
        edges = []
        while (event := session.poll_input_event(0)) is not None:
            edges.append(event)
        return edges
    # This is consumer policy: group before assigning ABXY priority. SDK does not
    # pick business actions. Reverse enumeration to demonstrate order independence.
    def operations(edges):
        groups = defaultdict(list)
        for e in edges:
            groups[e.generation, e.connection_generation, e.receive_sequence].append(e)
        out = []
        for key in sorted(groups):
            group = groups[key]
            assert {e.event_index for e in group} == set(range(group[0].event_count))
            e = group[0]
            left, right = e.context.left, e.context.right
            levels = [left.input.value('ax_button'), left.input.value('by_button'),
                      right.input.value('ax_button'), right.input.value('by_button')]
            if not any(x.pressed for x in group):
                continue
            if all(levels): out.append('calibrate')
            elif left.input.value('grip') > .5 and levels[3]: out.append('discard')
            elif left.input.value('grip') > .5 and levels[2]: out.append('record')
        return out
    with XrSession(config) as session:
        peer, _ = _connect_fake_headset(config.pose_port)
        try:
            for n, grip, keys in [(1,0,''),(2,.9,'a'),(3,0,''),(4,.8,'b'),(5,0,''),(6,1,'abxy'),(7,0,'')]:
                _send_frame(peer, 'XrStateFrame', sample(n,grip,keys))
            assert _wait_until(lambda: session.stats().frames_received == 7)
            assert session.latest().controllers.left.input.value('grip') == 0
            edges = drain(session)
            assert operations(edges) == ['record','discard','calibrate']
            assert operations(list(reversed(edges))) == ['record','discard','calibrate']
            press = edges[0]
            assert press.context.left.input.sample_timestamp_ns == 103
            assert press.context.right.input.sample_timestamp_ns == 203
            assert not press.context.left.pose.valid and press.context.right.pose.valid
            assert press.context_input_present == (True, True)
            with pytest.raises(TypeError): press.context.left.input.values['grip'] = 0
            assert press.context.left.input.value('trigger') == .3
            # Four edges/frame: capacity cannot cut a retained frame into pieces.
            for n in range(8, 308):
                _send_frame(peer, 'XrStateFrame', sample(n,0,'abxy' if n % 2 == 0 else ''))
            assert _wait_until(lambda: session.stats().frames_received == 307)
            overflow = drain(session)
            assert len(overflow) == 256 and session.stats().input_events_dropped == 944
            assert all(e.event_count == 4 and e.dropped_before == 944 for e in overflow)
            operations(overflow)
            # Missing controller is preserved, no invented release or old input.
            frame = sample(7,0,'a'); frame['controllers']['left'] = None
            _send_frame(peer,'XrStateFrame',frame)
            assert _wait_until(lambda: session.stats().frames_received == 308)
            missing = drain(session)
            assert missing and missing[0].context.left is None
            assert missing[0].context_input_present == (False, True)
            # A present controller with an absent input object stays distinguishable
            # from input={} and never borrows an earlier left input.
            frame = sample(7,0,'b'); del frame['controllers']['left']['input']
            _send_frame(peer,'XrStateFrame',frame)
            assert _wait_until(lambda: session.stats().frames_received == 309)
            absent = drain(session)
            assert absent[0].context.left is not None
            assert absent[0].context_input_present == (False, True)
            assert dict(absent[0].context.left.input.values) == {}
            frame = sample(7,0,'a'); frame['controllers']['left']['input'] = {}
            _send_frame(peer,'XrStateFrame',frame)
            assert _wait_until(lambda: session.stats().frames_received == 310)
            assert drain(session)[0].context_input_present == (True, True)
            assert press.context.left.input.value('grip') == .9  # survives later frames
            _send_frame(peer,'XrStateFrame',sample(7,1,'abxy'))
            assert _wait_until(lambda: session.stats().frames_received == 311)
            peer.close()
            assert _wait_until(lambda: not session.stats().connected)
            assert drain(session) == []
            peer, _ = _connect_fake_headset(config.pose_port)
            _send_frame(peer,'XrStateFrame',sample(7,1,'abxy'))
            assert _wait_until(lambda: session.stats().frames_received == 312)
            new = drain(session)
            assert len(new) == 4 and all(e.connection_generation == 2 for e in new)
            assert all(e.receive_sequence > missing[0].receive_sequence for e in new)
        finally:
            peer.close()
        session.close(); session.start()
        assert session.poll_input_event(0) is None
        assert session.stats().generation == 2


def test_input_event_legacy_constructor():
    from operator_xr import InputEvent
    event = InputEvent(1,1,1,1,1,1,'right','ax_button',True)
    assert event.context is None and event.event_count == 0


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_same_domain_age_cache_restart_close_and_foreign(binding, monkeypatch):
    import time
    from dataclasses import replace
    config = _config()
    session = XrSession(config)
    assert session.host_clock() is None and session.latest_snapshot() is None
    session.start()
    # Delay before Hello/sample is intentionally excluded from receive age.
    time.sleep(.08)
    peer, _ = _connect_fake_headset(config.pose_port)
    try:
        time.sleep(.08)
        begin = time.monotonic_ns()
        frame = _frame(1); frame['timestamp_ns'] = 9_000_000_000_000_000_000
        _send_frame(peer, 'XrStateFrame', frame)
        snap = session.wait_snapshot(0,1)
        observed = time.monotonic_ns()
        assert 0 <= snap.age_ns <= observed - begin
        assert snap.age_ns == snap.host_now_ns - snap.received_timestamp_ns
        assert snap.received_timestamp_ns >= 150_000_000
        assert snap.time_domain_id == session.host_clock().time_domain_id
        age1 = session.snapshot_age_ns(snap)
        before = time.monotonic_ns(); time.sleep(.04)
        age2 = session.snapshot_age_ns(snap); after = time.monotonic_ns()
        # RPC scheduling/transport bounded tolerance, using independent host monotonic.
        assert abs((age2 - age1) - (after - before)) < 30_000_000
        assert age2 > age1 + 30_000_000
        with XrSession(_config()) as other:
            assert other.stats().generation == snap.generation == 1
            with pytest.raises(ValueError, match='stale host time domain'):
                other.snapshot_age_ns(snap)
        for invalid in [replace(snap, received_timestamp_ns=2**64-1),
                        replace(snap, receive_sequence=0), replace(snap, receive_sequence=2**64-1),
                        replace(snap, time_domain_id=''), replace(snap, generation=0)]:
            with pytest.raises(ValueError): session.snapshot_age_ns(invalid)
        # Wall time and headset clock are not operands in the age calculation.
        monkeypatch.setattr(time,'time',lambda: -1e20)
        frame['timestamp_ns'] = 1; _send_frame(peer,'XrStateFrame',frame)
        new = session.wait_snapshot(snap.receive_sequence,1)
        assert new.frame.timestamp_ns == 1 and new.age_ns >= 0
        assert session.snapshot_age_ns(snap) >= age2
        time.sleep(.03)  # delayed consumption must count from actual receive
        delayed = session.latest_snapshot()
        assert delayed.age_ns >= 25_000_000
        # Clock/snapshot sampled concurrently never produce an unsigned wrap.
        errors = []
        def reader():
            try:
                for _ in range(20):
                    value = session.latest_snapshot()
                    assert value.age_ns == value.host_now_ns - value.received_timestamp_ns >= 0
                    assert session.snapshot_age_ns(value) >= value.age_ns
            except BaseException as e: errors.append(e)
        workers = [threading.Thread(target=reader) for _ in range(3)]
        for worker in workers: worker.start()
        peer.close()
        assert _wait_until(lambda: not session.stats().connected)
        session.close()
        for worker in workers: worker.join(5); assert not worker.is_alive()
        assert errors == []
        assert not session.latest_snapshot().connected
        assert not session.host_clock().running
        age3 = session.snapshot_age_ns(snap); time.sleep(.02)
        assert session.snapshot_age_ns(snap) > age3 + 15_000_000
        session.start()
        assert session.latest_snapshot() is None
        assert session.host_clock().time_domain_id != snap.time_domain_id
        with pytest.raises(ValueError, match='stale host time domain'): session.snapshot_age_ns(snap)
    finally:
        peer.close(); session.close()


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
@pytest.mark.parametrize('left', [None, {}, {'input': {}},
    {'input': {'sample_timestamp_ns': 9, 'values': {'grip': .8}}}])
def test_sdk_json_and_models_preserve_input_presence(binding, left):
    from operator_xr.models import frame_from_dict, frame_to_dict
    config = _config()
    with XrSession(config) as session:
        peer, _ = _connect_fake_headset(config.pose_port)
        try:
            frame = _frame(1)
            frame['controllers'] = {'left': left, 'right': {'input': {'values': {'ax_button': 1}}}}
            _send_frame(peer, 'XrStateFrame', frame)
            assert _wait_until(lambda: session.stats().frames_received == 1)
            present = left is not None and 'input' in left
            for snapshot in [json.loads(session._native.latest_snapshot_json()),
                             json.loads(session._native.wait_snapshot_json(0, 0))]:
                raw = snapshot['frame']['controllers']['left']
                assert (raw is None) == (left is None)
                assert snapshot['input_present'] == [present, True]
            raw_event = json.loads(session._native.poll_input_event_json(0))
            raw = raw_event['context']['left']
            assert (raw is None) == (left is None)
            assert raw_event['context_input_present'] == [present, True]
            snapshot = session.latest_snapshot()
            typed = snapshot.frame.controllers.left
            assert (typed is None) == (left is None)
            assert snapshot.input_present == (present, True)
            for typed_frame in [snapshot.frame, session.latest(), session.wait_snapshot(0, 0).frame]:
                encoded = frame_to_dict(typed_frame)
                assert frame_from_dict(encoded) == typed_frame
                raw = encoded['controllers']['left']
                assert (raw is None) == (left is None)
            # Poll through the Python model facade too, using a genuine next edge.
            frame['controllers']['right']['input']['values']['ax_button'] = 0
            _send_frame(peer, 'XrStateFrame', frame)
            assert _wait_until(lambda: session.stats().frames_received == 2)
            event = session.poll_input_event(0)
            assert event.context_input_present == (present, True)
            assert (event.context.left is None) == (left is None)
        finally:
            peer.close()


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
@pytest.mark.parametrize('unknown', [None, {}, {'input': {}},
    {'input': {'values': {'grip': .8, 'other_button': 0}}}])
def test_missing_input_never_replays_held_press(binding, unknown):
    config = _config()
    session = XrSession(config).start()
    peer, _ = _connect_fake_headset(config.pose_port)
    received = 0
    def send(controller):
        nonlocal received
        frame = _frame(1)  # Deliberately reused ID; sequence is the grouping cursor.
        frame['controllers'] = {'left': controller}
        _send_frame(peer, 'XrStateFrame', frame)
        received += 1
        assert _wait_until(lambda: session.stats().frames_received == received)
    down = {'input': {'values': {'ax_button': 1, 'grip': .8}}}
    up = {'input': {'values': {'ax_button': 0, 'grip': .8}}}
    try:
        send(down)
        first = session.poll_input_event(0)
        assert first.pressed and first.context.left.input.value('grip') == .8
        send(unknown)
        assert session.poll_input_event(0) is None
        missing = session.latest_snapshot().frame.controllers.left
        assert (missing is None) == (unknown is None)
        if missing is not None:
            assert session.latest_snapshot().input_present == ('input' in unknown, False)
            assert 'ax_button' not in missing.input.values
        send(down)
        assert session.poll_input_event(0) is None
        send(unknown)
        send(up)
        release = session.poll_input_event(0)
        assert not release.pressed
        send(down)
        press = session.poll_input_event(0)
        assert press.pressed and press.receive_sequence > release.receive_sequence > first.receive_sequence
        assert session.poll_input_event(0) is None
        peer.close()
        assert _wait_until(lambda: not session.stats().connected)
        peer, _ = _connect_fake_headset(config.pose_port)
        send(down)
        fresh = session.poll_input_event(0)
        assert fresh.pressed and fresh.connection_generation == 2
        assert fresh.generation == first.generation
        peer.close()
        session.close(); session.start()
        assert session.stats().generation == 2
        received = 0
        peer, _ = _connect_fake_headset(config.pose_port)
        send(down)
        fresh = session.poll_input_event(0)
        assert fresh.pressed and fresh.generation == 2 and fresh.connection_generation == 1
    finally:
        peer.close()
        session.close()


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_retained_baseline_capacity_is_observable_and_fail_closed(binding):
    config = _config()
    with XrSession(config) as session:
        peer, _ = _connect_fake_headset(config.pose_port)
        try:
            # Rotate names with no release: retention must not grow unbounded.
            for n in range(1025):
                frame = _frame(n)
                frame['controllers'] = {'left': {'input': {'values': {f'{n}_button': 1}}}}
                _send_frame(peer, 'XrStateFrame', frame)
            assert _wait_until(lambda: session.stats().frames_received == 1025)
            assert session.stats().input_baseline_exhausted
            assert session.stats().input_baseline_overflows == 1
            assert session.stats().input_events_dropped == 768
            retained = []
            while (edge := session.poll_input_event(0)) is not None:
                retained.append(edge)
            assert len(retained) == 256
            assert all(e.event_count == 1 and e.event_index == 0 for e in retained)
            frame['controllers']['left']['input']['values'] = {'0_button': 1}
            _send_frame(peer, 'XrStateFrame', frame)
            assert _wait_until(lambda: session.stats().frames_received == 1026)
            assert session.poll_input_event(0) is None
            peer.close()
            assert _wait_until(lambda: not session.stats().connected)
            peer, _ = _connect_fake_headset(config.pose_port)
            _send_frame(peer, 'XrStateFrame', frame)
            assert _wait_until(lambda: session.stats().frames_received == 1027)
            assert not session.stats().input_baseline_exhausted
            assert session.stats().input_baseline_overflows == 1
            assert session.poll_input_event(0).pressed
            peer.close()
            session.close(); session.start()
            assert session.stats().input_baseline_overflows == 0
            assert not session.stats().input_baseline_exhausted
            peer, _ = _connect_fake_headset(config.pose_port)
            _send_frame(peer, 'XrStateFrame', frame)
            assert _wait_until(lambda: session.stats().frames_received == 1)
            assert session.poll_input_event(0).generation == 2
        finally:
            peer.close()


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_connection_flush_invalidates_consumer_held_state(binding):
    config = _config()
    with XrSession(config) as session:
        peer, _ = _connect_fake_headset(config.pose_port)
        def frame(pressed):
            data = _frame(1)
            data['controllers'] = {'left': {'input': {'values': {'ax_button': int(pressed), 'grip': .9}}}}
            return data
        try:
            _send_frame(peer, 'XrStateFrame', frame(True))
            assert _wait_until(lambda: session.stats().frames_received == 1)
            press = session.poll_input_event(0)
            assert press.pressed
            held = True  # Consumer has acted on a press; release not consumed yet.
            _send_frame(peer, 'XrStateFrame', frame(False))
            assert _wait_until(lambda: session.stats().frames_received == 2)
            before = session.stats()
            peer.close()
            assert _wait_until(lambda: not session.stats().connected)
            after = session.stats()
            assert after.input_events_dropped == before.input_events_dropped + 1
            assert session.poll_input_event(0) is None
            # Consumer policy: loss/connection changes invalidate held state.
            if after.input_events_dropped != before.input_events_dropped or not after.connected:
                held = None
            assert held is None  # unknown, never a reliable synthetic release
            peer, _ = _connect_fake_headset(config.pose_port)
            _send_frame(peer, 'XrStateFrame', frame(False))
            assert _wait_until(lambda: session.stats().frames_received == 3)
            assert session.stats().connection_generation == press.connection_generation + 1
            assert session.poll_input_event(0) is None
            _send_frame(peer, 'XrStateFrame', frame(True))
            assert _wait_until(lambda: session.stats().frames_received == 4)
            fresh = session.poll_input_event(0)
            assert fresh.pressed and fresh.connection_generation == 2
            assert fresh.receive_sequence > press.receive_sequence
        finally:
            peer.close()


@pytest.mark.parametrize('binding', ['python', 'rust', 'cpp'], indirect=True)
def test_dropped_before_includes_later_oversized_batch_at_dequeue(binding):
    config = _config()
    with XrSession(config) as session:
        peer, _ = _connect_fake_headset(config.pose_port)
        try:
            first = _frame(1)
            first['controllers'] = {'left': {'input': {'values': {'held_button': 1}}}}
            oversized = _frame(2)
            oversized['controllers'] = {'right': {'input': {'values': {f'{n}_button': 1 for n in range(300)}}}}
            _send_frame(peer, 'XrStateFrame', first)
            _send_frame(peer, 'XrStateFrame', oversized)
            assert _wait_until(lambda: session.stats().frames_received == 2)
            assert session.stats().input_events_dropped == 300
            event = session.poll_input_event(0)
            assert event.frame_id == 1 and event.receive_sequence == 1
            assert event.dropped_before == 300  # loss occurred in later receive_sequence=2
            assert event.event_count == 1
            assert session.poll_input_event(0) is None
        finally:
            peer.close()


def test_legacy_snapshot_constructor_has_unknown_input_presence():
    from operator_xr import FrameSnapshot
    from operator_xr.models import frame_from_dict
    snapshot = FrameSnapshot(1, 1, 1, 1, True, frame_from_dict({'schema_version': 1}))
    assert snapshot.input_present is None
