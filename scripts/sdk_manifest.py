#!/usr/bin/env python3
"""Describe candidate artifacts without pretending QA/release has completed."""
import argparse
import hashlib
import json
import re
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]

def git(*args):
    return subprocess.check_output(['git', '-C', str(ROOT), *args], text=True).strip()

def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b''): h.update(chunk)
    return h.hexdigest()

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--artifact', action='append', default=[], metavar='NAME=FILE')
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--integration-baseline', default='005b4ce864bcecb35e93604c8222ae2b084d2b8e')
    args = parser.parse_args()
    if git('diff', 'HEAD', '--name-only'):
        raise SystemExit('Commit tracked source changes before producing an immutable manifest')
    protocols = sorted(set(ROOT.glob('specs/**/*')) | set(ROOT.glob('rust/crates/teleop-protocol/src/*.rs')))
    protocols = {str(p.relative_to(ROOT)): digest(p) for p in protocols if p.is_file()}
    artifacts = {}
    for item in args.artifact:
        name, value = item.split('=', 1)
        path = Path(value)
        if name in artifacts: raise SystemExit(f'duplicate artifact name: {name}')
        artifacts[name] = {'file': path.name, 'sha256': digest(path), 'bytes': path.stat().st_size}
    manifest = {
        'schema': 'operator.sdk_candidate.v1',
        'version': (ROOT / 'VERSION').read_text().strip(),
        'channel': 'candidate', 'publishable': False,
        'distributions': {
            'python': {'package': 'operator-xr', 'module': 'operator_xr'},
            'rust': {'package': 'operator-xr', 'crate': 'operator_xr'},
            'cpp': {'package': 'operator-xr', 'cmake_package': 'OperatorXR',
                    'cmake_target': 'OperatorXR::operator_xr', 'library': 'operator_xr',
                    'c_abi_package': 'operator-xr-c'},
        },
        'source_commit': git('rev-parse', 'HEAD'),
        'integration_baseline': args.integration_baseline,
        'repository': 'https://github.com/lovemoon-ai/operator',
        'protocol_and_spec_files': protocols,
        'blueprint_spec_sha256': re.search(r'SPEC_SHA256: &str = "([a-f0-9]+)"', (ROOT / 'rust/crates/teleop-protocol/src/blueprint_spec.rs').read_text()).group(1),
        'xr_state_schema_version': 1,
        'media_protocol': 'OLCP v1',
        'artifacts': artifacts,
        'release_requirements': ['passing same-version QA report', 'Pico/Quest APK hashes',
            'physical headset and robot verification', 'upstream immutable commit/tag',
            'all platform artifacts and install checks'],
        'apk_status': 'NOT BUILT: release QA gate not passed',
    }
    args.output.write_text(json.dumps(manifest, indent=2, sort_keys=True) + '\n')

if __name__ == '__main__': main()
