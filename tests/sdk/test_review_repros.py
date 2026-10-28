"""Reviewer repros for bc58ca R1/R2/R3 (three bindings via the shared wire peer).

Assertions encode the AUTHORIZED TARGET behaviour, so on ff3a477 they FAIL
(that is the repro); after the fix they should pass. Run with tests/sdk on
PYTHONPATH so the conformance fixtures/helpers are reused unchanged.
"""
import pytest
from test_conformance import (binding, _config, _connect_fake_headset,  # noqa: F401
                              _send_frame, _frame, _wait_until)
from operator_xr.session import XrSession

BINDINGS = ['python', 'rust', 'cpp']


def _drain(s):
    out = []
    while (e := s.poll_input_event(0)) is not None:
        out.append(e)
    return out


def _f(n, left, right):
    fr = _frame(n)
    fr['controllers'] = {'left': left, 'right': right}
    return fr


def _send_wait(session, peer, frame, count):
    _send_frame(peer, 'XrStateFrame', frame)
    assert _wait_until(lambda: session.stats().frames_received == count)


@pytest.mark.parametrize('binding', BINDINGS, indirect=True)
def test_r1_snapshot_presence_absent_vs_empty(binding):
    """R1: snapshot must distinguish controller-without-input from input={}."""
    cfg = _config()
    with XrSession(cfg) as s:
        peer, _ = _connect_fake_headset(cfg.pose_port)
        try:
            press = {'input': {'values': {'a_button': 1}}}
            _send_wait(s, peer, _f(1, {'pose': {'valid': True}}, press), 1)   # left input absent
            absent_snap = s.latest_snapshot()
            absent_ev = _drain(s)[0]
            _send_wait(s, peer, _f(2, {'input': {}}, {'input': {'values': {}}}), 2)  # left input {}
            empty_snap = s.latest_snapshot()
            assert absent_ev.context_input_present == (False, True)          # passes on ff3a477
            # ff3a477: FrameSnapshot has no presence; both frames' left input look identical.
            assert getattr(absent_snap, 'input_present', None) is not None, 'R1: snapshot lacks presence'
            assert tuple(absent_snap.input_present) == (False, True)
            assert tuple(empty_snap.input_present) == (True, True)
        finally:
            peer.close()


@pytest.mark.parametrize('binding', BINDINGS, indirect=True)
def test_r2_held_press_across_missing_controller_input_key(binding):
    """R2: one physical hold => exactly one press, despite gaps; release once."""
    cfg = _config()
    held = {'input': {'values': {'a_button': 1, 'grip': .9}}}
    released = {'input': {'values': {'a_button': 0, 'grip': 0}}}
    gaps = [None, {}, {'input': {'values': {'grip': .9}}}]   # no controller / no input / no key
    with XrSession(cfg) as s:
        peer, _ = _connect_fake_headset(cfg.pose_port)
        try:
            n = 0
            for right in [held] + [x for g in gaps for x in (g, held)] + [released]:
                n += 1
                _send_wait(s, peer, _f(n, None, right), n)
            edges = [(e.action, e.pressed) for e in _drain(s) if e.action == 'a_button']
            # ff3a477: [('a_button', True)] * 4 + [('a_button', False)]
            assert edges == [('a_button', True), ('a_button', False)], edges
        finally:
            peer.close()


@pytest.mark.parametrize('binding', BINDINGS, indirect=True)
def test_r3_disconnect_flush_is_observable(binding):
    """R3 (flush kept by decision): the lost release must be observable; no fake release."""
    cfg = _config()
    with XrSession(cfg) as s:
        peer, _ = _connect_fake_headset(cfg.pose_port)
        a = lambda v: {'input': {'values': {'a_button': v}}}
        _send_wait(s, peer, _f(1, None, a(1)), 1)
        press = s.poll_input_event(0)
        assert press is not None and press.pressed
        _send_wait(s, peer, _f(2, None, a(0)), 2)          # release received, not yet polled
        dropped_before = s.stats().input_events_dropped
        peer.close()
        assert _wait_until(lambda: not s.stats().connected)
        peer, _ = _connect_fake_headset(cfg.pose_port)
        try:
            _send_wait(s, peer, _f(3, None, a(0)), 3)
            assert _drain(s) == []                          # no invented release
            st = s.stats()
            # Consumer-visible invalidation signals required by the contract:
            assert st.input_events_dropped == dropped_before + 1
            assert s.latest_snapshot().connection_generation == press.connection_generation + 1
        finally:
            peer.close()
