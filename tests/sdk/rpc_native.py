"""Test-only adapter: exercise real Rust/C++ public APIs with the same wire peers."""
import json
import math
import queue
import subprocess
import threading
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

class RpcNative:
    executable: str

    def __init__(self, **config):
        if 'video_feeds_json' in config:
            config['video_feeds'] = json.loads(config.pop('video_feeds_json'))
        if 'capture_streams_json' in config:
            value = config.pop('capture_streams_json')
            config['capture_streams'] = json.loads(value) if value else None
        self.process = subprocess.Popen([self.executable, json.dumps(config)], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, text=True, bufsize=1)
        ready = self.process.stdout.readline().strip()
        if ready != 'READY':
            self.process.stdin.close()
            self.process.wait(timeout=5)
            self.process.stdout.close()
            if ready.startswith('ERROR\t-1\t'):
                raise ValueError(ready.split('\t', 2)[2])
            raise RuntimeError(ready or 'driver startup failed')
        self.lock = threading.Lock()
        self.pending = {}
        self.seq = 0
        self.reader_error = None
        def reader():
            try:
                for line in self.process.stdout:
                    seq, code, value = line.rstrip('\n').split('\t', 2)
                    with self.lock:
                        response = self.pending.get(int(seq))
                    if response is not None:
                        response.put((int(code), value))
                reason = 'driver exited before replying'
            except Exception as error:
                reason = f'driver response failed: {error}'
            finally:
                with self.lock:
                    self.reader_error = reason
                    for response in self.pending.values():
                        response.put((-2, reason))
        self.reader = threading.Thread(target=reader, daemon=True)
        self.reader.start()

    def call(self, method, after=0, timeout=0, body=''):
        if timeout is not None and (not math.isfinite(timeout) or timeout < 0 or timeout > 9e15):
            raise ValueError('timeout_seconds must be finite and non-negative')
        ms = -1 if timeout is None else int(timeout * 1000)
        with self.lock:
            if self.reader_error is not None:
                raise RuntimeError(self.reader_error)
            self.seq += 1
            seq = self.seq
            response = queue.Queue()
            self.pending[seq] = response
            self.process.stdin.write(f'{seq}\t{method}\t{after}\t{ms}\t{body}\n')
            self.process.stdin.flush()
        try:
            code, value = response.get(timeout=30)
        finally:
            with self.lock:
                self.pending.pop(seq, None)
        if code < 0:
            raise (ValueError if code == -1 else RuntimeError)(value)
        return value if code == 0 else None

    def dispose(self):
        try:
            if self.process.poll() is None:
                self.close()
        finally:
            self.process.stdin.close()
            try:
                self.process.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait(timeout=5)
                raise
            finally:
                self.reader.join(timeout=2)
                self.process.stdout.close()
        if self.process.returncode:
            raise RuntimeError(f'driver exited with status {self.process.returncode}')

    def start(self): self.call('start')
    def close(self): self.call('close')
    def is_running(self): return json.loads(self.call('is_running'))
    def stats_json(self): return self.call('stats_json')
    def latest_json(self): return self.call('latest_json')
    def wait_next_json(self, after_frame_id=0, timeout_seconds=None): return self.call('wait_next_json', after_frame_id, timeout_seconds)
    def wait_snapshot_json(self, after_sequence=0, timeout_seconds=None): return self.call('wait_snapshot_json', after_sequence, timeout_seconds)
    def poll_input_event_json(self, timeout_seconds=None): return self.call('poll_input_event_json', timeout=timeout_seconds)
    def poll_blueprint_event_json(self, timeout_seconds=None): return self.call('poll_blueprint_event_json', timeout=timeout_seconds)
    def set_blueprint_json(self, payload): self.call('set_blueprint_json', body=payload)
    def clear_blueprint(self): self.call('clear_blueprint')
    def publish_blueprint_state_json(self, payload): self.call('publish_blueprint_state_json', body=payload)
    def update_blueprint_values_json(self, payload, timestamp_ns): return int(self.call('update_blueprint_values_json', after=timestamp_ns, body=payload))
    def streams_status_json(self): return self.call('streams_status_json')
    def send_streams_control_json(self, payload): self.call('send_streams_control_json', body=payload)
    def poll_media_frame(self, timeout_seconds=None):
        value = self.call('poll_media_frame', timeout=timeout_seconds)
        if value is None: return None
        value = json.loads(value)
        return (*value[:4], bytes(value[4]))
    def send_media_down_frame(self, frame_type, flags, pts_ns, duration_ns, payload):
        self.call('send_media_down_frame', body=json.dumps([frame_type, flags, pts_ns, duration_ns, list(payload)]))
    def poll_blueprint_event_envelope_json(self, timeout_seconds=None):
        return self.call('poll_blueprint_event_envelope_json', timeout=timeout_seconds)
    def blueprint_spec_sha256(self): return self.call('spec_hash')
    def blueprint_spec_version(self): return int(self.call('spec_version'))

    def latest_snapshot_json(self): return self.call('latest_snapshot_json')
    def host_clock_json(self): return self.call('host_clock_json')
    def frame_age_ns_json(self, payload): return int(self.call('frame_age_ns_json', body=payload))
