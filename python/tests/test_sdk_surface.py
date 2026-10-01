"""Boundary contracts of the public SDK; host tests, no hardware claims."""
import asyncio
import importlib.util
from pathlib import Path
import sys
from unittest.mock import patch

import pytest
from operator_xr import BridgeConfig, VideoFeedConfig, XrSession
import operator_xr.session as module

@pytest.mark.parametrize('change', [
    {'name': ''}, {'name': 3}, {'command': 'ffmpeg'}, {'command': ('',)},
    {'command': ()}, {'rtsp_url': 'rtsp://source'}, {'tcp_port': 0},
    {'tcp_port': 65536}, {'udp_port': 0}, {'width': 0}, {'height': -1},
    {'fps': 0}, {'transport': 'invalid'}, {'codec': 'invalid'},
])
def test_video_config_invalid_boundary(change):
    values = dict(name='camera', tcp_port=12345, command=('ffmpeg',))
    values.update(change)
    with pytest.raises(ValueError): VideoFeedConfig(**values)

@pytest.mark.parametrize('change', [
    {'streams': ()}, {'streams': 'head'}, {'streams': ('head', 'head')},
    {'streams': ('unknown',)}, {'video_feeds': 'camera'}, {'video_feeds': ('camera',)},
    {'video_feeds': (VideoFeedConfig('a', 1, command=('x',)), VideoFeedConfig('a', 2, command=('x',)))},
    {'video_feeds': (VideoFeedConfig('a', 1, command=('x',)), VideoFeedConfig('b', 1, command=('x',)))},
    {'capture_streams': {}}, {'media_up_port': True}, {'media_down_port': -1},
    {'media_up_port': 65536},
])
def test_bridge_config_invalid_boundary(change):
    with pytest.raises(ValueError): BridgeConfig(**change)

def test_config_normalization_and_video_transports():
    for transport in ('tcp', 'udp', 'auto'):
        feed = VideoFeedConfig('camera', 12345, rtsp_url='rtsp://source', udp_port=12346,
                               transport=transport, codec='hevc', stereo=True)
        data = feed.to_dict()
        assert data['transport'] == transport and data['codec'] == 'hevc'
        assert data['stereo'] and data['udp_port'] == 12346 and data['command'] == []
        assert BridgeConfig(streams=['head'], video_feeds=[feed]).video_feeds == (feed,)

def test_missing_extension_has_actionable_error_and_import_keeps_tools_usable():
    # Import a second copy with the extension deliberately unavailable. Does not
    # replace a device test; this verifies the documented optional-import path.
    name = 'operator_xr._session_without_native_test'
    spec = importlib.util.spec_from_file_location(name, Path(module.__file__))
    copy = importlib.util.module_from_spec(spec)
    with patch.dict(sys.modules, {name: copy, 'operator_xr._native': None}):
        spec.loader.exec_module(copy)
        with pytest.raises(RuntimeError, match='native extension is not installed'):
            copy.XrSession()

from dataclasses import replace, asdict
from operator_xr import Blueprint, BlueprintComponent, BlueprintTransform, BlueprintState, BlueprintEvent
from operator_xr.blueprint import LIMITS

@pytest.mark.parametrize('change', [
    {'position': (0,0)}, {'rotation': (0,0,0,0)}, {'scale': (0,1,1)},
    {'position': ('a',0,0)}, {'position': (float('inf'),0,0)},
])
def test_blueprint_transform_rejects_invalid_geometry(change):
    with pytest.raises(ValueError): BlueprintTransform(**change)

@pytest.mark.parametrize('change', [
    {'user_overridable': 1}, {'properties': {'': 'x'}},
    {'properties': {'unknown': True}}, {'bindings': {'unknown': 'value'}},
])
def test_blueprint_component_rejects_invalid_contract(change):
    with pytest.raises(ValueError): BlueprintComponent('label', 'label', **change)

@pytest.mark.parametrize('change', [
    {'schema': 'invalid'}, {'blueprint_id': ''}, {'values': {'': True}},
    {'values': {str(i): True for i in range(int(LIMITS['state_values'])+1)}},
])
def test_blueprint_state_rejects_bad_identity_or_values(change):
    args = dict(blueprint_id='bp', blueprint_revision=1, sequence=1, timestamp_ns=0, values={})
    args.update(change)
    with pytest.raises(ValueError): BlueprintState(**args)

def test_blueprint_rejects_component_limit_and_conflicting_bindings():
    with pytest.raises(ValueError):
        Blueprint('bp', tuple(BlueprintComponent.label(str(i)) for i in range(int(LIMITS['components'])+1)))
    with pytest.raises(ValueError, match='conflicting contracts'):
        Blueprint('bp', (BlueprintComponent.label('a', text_binding='same'),
                         BlueprintComponent.label('b', visible_binding='same')))

def test_blueprint_event_validation_boundaries():
    button = BlueprintComponent.palm_menu('button', title='Button', action='press', value_binding='on')
    bp = Blueprint('bp', (button,))
    event = BlueprintEvent('bp',1,1,0,'button','press',True)
    bp.validate_event(event)
    for change in [dict(blueprint_id='other'),dict(component_id='missing'),dict(action='undeclared'),dict(value=23)]:
        with pytest.raises(ValueError): bp.validate_event(replace(event, **change))
    with pytest.raises(ValueError): replace(event, blueprint_id='')
    with pytest.raises(ValueError): bp.validate_state_values({'unknown': True})

def test_optional_builder_bindings_roundtrip():
    menu = BlueprintComponent.menu_item('m',title='Menu',action='toggle',value_binding='on',available_binding='available',visible_binding='visible')
    assert menu.to_dict()['bindings']['visible'] == 'visible'
    binding = BlueprintComponent.input_binding('i',action='act',available_binding='a',required_binding='r',acknowledged_request_binding='ack',success_binding='ok',message_binding='msg')
    assert binding.to_dict()['bindings']['message'] == 'msg'
    robot = BlueprintComponent.robot_model('r', asset_sha256='a'*64, asset_size=32, asset_port=8000,joint_names=('joint',),joint_positions_binding='j',base_pose_binding='base',sample_binding='sample',visible_binding='v')
    assert robot.to_dict()['bindings']['visible'] == 'v'
    with pytest.raises(ValueError, match='SHA-256'):
        BlueprintComponent.robot_model('r',asset_sha256='INVALID',asset_size=32,asset_port=8000,joint_names=(),joint_positions_binding='j',base_pose_binding='b',sample_binding='s')

import json
from operator_xr import _native

def test_native_publisher_roundtrip_and_error_translation():
    p = _native.NativeBlueprintPublisher()
    assert p.blueprint_spec_version() == 1
    assert len(p.blueprint_spec_sha256()) == 64
    for method in (p.definition_message_json, p.state_message_json):
        with pytest.raises(RuntimeError): method()
    bp = Blueprint('native.surface', (BlueprintComponent.palm_menu('button',title='Button',action='press',value_binding='on'),))
    p.set_blueprint_json(json.dumps(bp.to_dict()))
    assert json.loads(p.definition_message_json())['blueprint']['blueprint_id'] == 'native.surface'
    state = BlueprintState('native.surface',1,1,5,{'on':True})
    p.publish_blueprint_state_json(json.dumps(state.to_dict()))
    assert json.loads(p.state_message_json())['state']['values'] == {'on':True}
    event = asdict(BlueprintEvent('native.surface',1,1,9,'button','press',True))
    message = json.dumps({'type':'BlueprintEvent', 'event':event})
    assert json.loads(p.parse_event_message_json(message)) == event
    descriptor = json.loads(p.descriptor_message_json('{"device":{"type":"test","name":"test"},"control_schema":{}}'))
    assert descriptor['type'] == 'Descriptor'
    for method in (p.set_blueprint_json,p.publish_blueprint_state_json,p.descriptor_message_json,p.parse_event_message_json):
        with pytest.raises(ValueError): method('{')
    with pytest.raises(ValueError): p.update_blueprint_values_json('{',0)
    with pytest.raises(ValueError): p.parse_event_message_json('{"type":"Hello"}')
    with pytest.raises(ValueError): p.parse_event_message_json(message.replace('native.surface','other'))
    p.clear_blueprint()
    with pytest.raises(ValueError): p.parse_event_message_json(message)

@pytest.mark.parametrize('kwargs', [
    {'streams': []}, {'discovery_unicast_targets': ['not-an-ip']},
    {'video_feeds_json': '{'}, {'video_feeds_json': '[{"name":"bad","tcp_port":1}]'},
    {'capture_streams_json': '{'}, {'capture_streams_json': '{"schema_version":99}'},
])
def test_native_configuration_errors_are_value_errors(kwargs):
    with pytest.raises(ValueError): _native.NativeSession(**kwargs)

def test_native_stopped_session_error_translation():
    s = _native.NativeSession(discovery_unicast_targets=['127.0.0.1','::1'])
    for method in (s.poll_input_event_json,s.poll_blueprint_event_json,s.poll_blueprint_event_envelope_json,s.poll_media_frame):
        assert method(0) is None
        with pytest.raises(ValueError): method(-1)
    with pytest.raises(ValueError): s.wait_snapshot_json(0, -1)
    with pytest.raises(ValueError): s.publish_blueprint_state_json('{')
    with pytest.raises(ValueError): s.set_blueprint_json('{')
    with pytest.raises(RuntimeError): s.send_media_down_frame(1,0,0,0,b'')
    assert not s.is_running()

def test_blueprint_required_fields_and_binding_groups():
    from operator_xr.blueprint import PRIMITIVES
    for name, primitive in PRIMITIVES.items():
        if not primitive['user_visibility_override']:
            with pytest.raises(ValueError, match='visibility overrides'):
                BlueprintComponent('bad', name, user_overridable=True)
    with pytest.raises(ValueError, match='required'):
        BlueprintComponent('bad','menu_item')
    with pytest.raises(ValueError, match='required'):
        BlueprintComponent('bad','menu_item', properties={'title':'Menu','action':'press'})
    with pytest.raises(ValueError, match='binding group'):
        BlueprintComponent('bad','fingertip_tactile', bindings={'left_normal':'forces'})

def test_blueprint_client_filters_obsolete_events_and_keeps_polling():
    from operator_xr.blueprint import BlueprintClient
    from test_blueprint import FakeNative
    native=FakeNative()
    running=iter([True,True,False])
    client=BlueprintClient(native, lambda: next(running))
    event=asdict(BlueprintEvent('bp',1,1,9,'button','press',True))
    native.events.append(json.dumps(event))
    assert client.poll_event(0) is None  # no active definition
    bp=Blueprint('bp',(BlueprintComponent.palm_menu('button',title='Button',action='press',value_binding='on'),))
    client.set_blueprint(bp)
    native.events.append(json.dumps(dict(event,blueprint_revision=2)))
    assert client.poll_event(0) is None
    assert list(client.events(0)) == []  # timeout while still running must retry

    with pytest.raises(ValueError, match='at least one complete'):
        BlueprintComponent('bad','fingertip_tactile')
    tactile=BlueprintComponent.fingertip_tactile('touch',left_bindings={k:k for k in ('normal','tangential','direction','proximity','status')},visible_binding='show')
    assert tactile.to_dict()['bindings']['visible'] == 'show'
