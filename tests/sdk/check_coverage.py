#!/usr/bin/env python3
"""Gate the common SDK facade, with explicit denominators and source inventory.

Coverage proves exercised code/entry points, not exhaustive behavioral coverage.
The full raw reports retain dependency and Python-only tool coverage separately.
"""
import argparse
import ast
import json
from pathlib import Path
import re
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
PYTHON_FILES = [f'python/operator_xr/{name}.py' for name in
                ('__init__', 'session', 'models', 'blueprint', 'capture')]
RUST_FILES = [f'rust/crates/operator/src/{name}.rs' for name in
              ('lib', 'session', 'session_config')]
ABI_FILES = [f'rust/crates/operator-c/src/{name}.rs' for name in ('lib', 'session')]
NATIVE_FILES = ['rust/crates/pyoperator-native/src/lib.rs']
CPP_FILES = [f'cpp/liboperator/include/operator/{name}.hpp' for name in ('operator', 'session')]
CPP_PUBLIC_NAMES = {
    'operator.hpp': {'version', 'BlueprintPublisher', '~BlueprintPublisher', 'operator=',
                    'spec_sha256', 'spec_version', 'set_blueprint_json', 'clear',
                    'update_values_json', 'definition_message_json', 'state_message_json',
                    'descriptor_message_json', 'parse_event_message_json'},
    'session.hpp': {'SessionError', 'code', 'json', 'XrSession', '~XrSession', 'operator=',
                   'is_running', 'start', 'close', 'latest', 'wait_next', 'wait_snapshot',
                   'latest_snapshot', 'host_clock', 'frame_age_ns',
                   'stats_json', 'streams_status_json', 'set_blueprint_json', 'clear_blueprint',
                   'publish_blueprint_state_json', 'update_blueprint_values_json',
                   'streams_control_json', 'poll_blueprint_event', 'poll_blueprint_event_envelope',
                   'poll_input_event', 'poll_media_frame', 'send_media_down_frame'},
}


def relative(name):
    if '/python/operator_xr/' in name:
        return 'python/operator_xr/' + name.split('/python/operator_xr/', 1)[1]
    path = Path(name)
    return str(path.relative_to(ROOT)) if path.is_absolute() and path.is_relative_to(ROOT) else str(path)


def llvm_data(path):
    data = json.loads(path.read_text())
    files, functions = {}, []
    for unit in data['data']:
        for f in unit['files']:
            files[relative(f['filename'])] = f
        functions.extend(unit['functions'])
    return files, functions


def ratio(covered, total):
    return {'covered': covered, 'total': total,
            'percent': 100 * covered / total if total else None}


def llvm_summary(files, names):
    result = {}
    for metric in ('lines', 'branches'):
        values = [files[name]['summary'][metric] for name in names]  # absent file is an error
        result[metric] = ratio(sum(v['covered'] for v in values), sum(v['count'] for v in values))
    return result


def llvm_entry(functions, name, first, last):
    # Multiple monomorphizations and ABI consumers are a union for entry reachability.
    return any(f['count'] > 0 and any(relative(p) == name for p in f['filenames'])
               and first <= f['regions'][0][0] <= last for f in functions if f['regions'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--minimum', type=float, default=95)
    args = parser.parse_args()
    out = args.directory
    py = {relative(n): f for n, f in json.loads((out/'python.json').read_text())['files'].items()}
    rust, rust_functions = llvm_data(out/'rust.json')
    cpp, cpp_functions = llvm_data(out/'cpp.json')
    summary = {'scope': 'common public SDK facade and bindings; not entire repository or Python-only tools',
               'minimum': args.minimum, 'groups': {}, 'interfaces': []}
    values = [py[name]['summary'] for name in PYTHON_FILES]
    summary['groups']['Python facade'] = {
        'lines': ratio(sum(v['covered_lines'] for v in values), sum(v['num_statements'] for v in values)),
        'branches': ratio(sum(v['covered_branches'] for v in values), sum(v['num_branches'] for v in values))}
    for group, files, names in [('Rust facade', rust, RUST_FILES), ('C ABI', rust, ABI_FILES),
                                 ('Python native binding', rust, NATIVE_FILES), ('C++ facade', cpp, CPP_FILES),
                                 ('Socket I/O adapter', rust, ['rust/crates/xr-bridge/src/socket_io.rs'])]:
        summary['groups'][group] = llvm_summary(files, names)
    entries = summary['interfaces']
    for name in PYTHON_FILES:
        tree = ast.parse((ROOT/name).read_text())
        for owner in [tree] + [n for n in tree.body if isinstance(n, ast.ClassDef) and not n.name.startswith('_')]:
            for node in owner.body:
                if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                    continue
                if node.name.startswith('_') and node.name not in ('__init__', '__post_init__', '__enter__', '__exit__'):
                    continue
                body = node.body[1:] if isinstance(node.body[0], ast.Expr) and isinstance(node.body[0].value, ast.Constant) and isinstance(node.body[0].value.value, str) else node.body
                first = body[0].lineno
                # Executing a function definition is not a call; require its first executable body statement.
                executed = set(py[name]['executed_lines'])
                possible = executed | set(py[name]['missing_lines'])
                candidates = sorted(n for n in possible if first <= n <= node.end_lineno)
                hit = bool(candidates and candidates[0] in executed)
                entries.append(dict(language='Python', file=name, line=node.lineno,
                                    symbol=f'{getattr(owner,"name", "module")}.{node.name}', covered=hit))
    for name in RUST_FILES:
        lines = (ROOT/name).read_text().splitlines()
        for i, line in enumerate(lines):
            match = re.search(r'\bpub\s+(?:unsafe\s+)?(?:extern\s+"C"\s+)?fn\s+(\w+)', line)
            if match:
                entries.append(dict(language='C ABI' if name in ABI_FILES else 'Rust', file=name,
                                    line=i+1, symbol=match[1], covered=llvm_entry(rust_functions,name,i+1,i+1)))
    # C ABI inventory comes from the installed header, including macro-generated Rust exports.
    header = 'cpp/liboperator/include/operator/operator.h'
    for i, line in enumerate((ROOT/header).read_text().splitlines()):
        match = re.match(r'^[\w *]+\b(operator_\w+)\s*\(', line)
        if match:
            symbol = match[1]
            hit = any(f['name'] == symbol and f['count'] > 0 for f in rust_functions)
            entries.append(dict(language='C ABI',file=header,line=i+1,symbol=symbol,covered=hit))
    for name in CPP_FILES:
        lines = (ROOT/name).read_text().splitlines()
        for i, line in enumerate(lines):
            if '= delete' in line or line.lstrip().startswith('//'):
                continue
            # Declaration lines only; never count a call on the right-hand side.
            declaration = line.split('{',1)[0]
            for symbol in CPP_PUBLIC_NAMES[Path(name).name]:
                match = re.search(r'(?<![\w~])'+re.escape(symbol)+r'\s*\(', declaration)
                if match:
                    # C++ coverage starts at the opening body, including multiline move constructors.
                    last = i+1
                    while '{' not in lines[last-1] and last < len(lines): last += 1
                    entries.append(dict(language='C++',file=name,line=i+1,symbol=symbol,
                                        covered=llvm_entry(cpp_functions,name,i+1,last)))
                    break
    failed = []
    summary['test_runs'] = {}
    rust_log = out/'rust-tests.log'
    results = re.findall(r'test result: (?:ok|FAILED)\. (\d+) passed; (\d+) failed; (\d+) ignored',
                         rust_log.read_text() if rust_log.exists() else '')
    passed = sum(int(row[0]) for row in results)
    rejected = sum(int(row[1]) + int(row[2]) for row in results)
    summary['test_runs']['rust-tests.log'] = ratio(passed, passed + rejected)
    if not passed or rejected:
        failed.append(f'Rust tests: {rejected} failed/ignored, {passed} passed')
    for filename in ('sdk-tests.xml','cpp-tests.xml','abi-tests.xml','abi-wire-tests.xml'):
        path = out/filename
        if not path.exists():
            failed.append(f'missing test result: {filename}')
            continue
        cases = list(ET.parse(path).iter('testcase'))
        bad = [c for c in cases if any(c.find(k) is not None for k in ('failure','error','skipped'))]
        summary['test_runs'][filename] = ratio(len(cases)-len(bad), len(cases))
        if not cases or bad:
            failed.append(f'{filename}: {len(bad)} failed/errored/skipped cases')
    for language in ('Python','Rust','C ABI','C++'):
        selected = [e for e in entries if e['language'] == language]
        result = ratio(sum(e['covered'] for e in selected),len(selected))
        summary['groups'].setdefault(language+' API',{})['entry_points'] = result
    for group, metrics in summary['groups'].items():
        for metric, result in metrics.items():
            value = result['percent']
            if result['total'] == 0 and metric != 'branches':
                failed.append(f'{group} {metric}: missing instrumentation or inventory')
            print(f'{group:23} {metric:12} {result["covered"]}/{result["total"]} '
                  + (f'{value:.2f}%' if value is not None else 'N/A (no branches)'))
            if value is not None and value < args.minimum:
                failed.append(f'{group} {metric}: {value:.2f}%')
    summary['passed'] = not failed
    summary['failures'] = failed
    (out/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
    for entry in entries:
        if not entry['covered']: print('UNCOVERED API:',entry)
    if failed: raise SystemExit('Coverage gate failed: '+', '.join(failed))

if __name__ == '__main__': main()
