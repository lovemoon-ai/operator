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
