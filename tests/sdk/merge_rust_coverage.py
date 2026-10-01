#!/usr/bin/env python3
"""Union Rust coverage by source location across test binaries and FFI libraries.

llvm-cov's multi-object export keeps one mapping for duplicate exported C names
with different function hashes (test build versus cdylib). Export each object
against the same profdata first; preserve the individual evidence and union
line and true/false branch hits by exact source coordinates. No code is omitted.
"""
import argparse
import json
from pathlib import Path
import re
import subprocess


def merge_branches(hits, branches):
    for branch in branches:
        for outcome in (0, 1):
            key = tuple(branch[:4]) + (outcome,)
            hits[key] = hits.get(key, False) or branch[4 + outcome] > 0


def merge_lines(hits, lcov_lines):
    for number, count in lcov_lines:
        hits[number] = hits.get(number, False) or count > 0


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('directory', type=Path)
    args = p.parse_args()
    out = args.directory
    target = out/'rust'
    sysroot = subprocess.check_output(['rustc','--print','sysroot'],text=True).strip()
    host = re.search(r'^host: (.+)$',subprocess.check_output(['rustc','-vV'],text=True),re.M)[1]
    llvm = str(Path(sysroot)/'lib/rustlib'/host/'bin/llvm-cov')
    exports = out/'rust-objects'
    exports.mkdir(exist_ok=True)
    totals = {}
    functions = []
    objects = []
    for folder in (target/'debug/deps',target/'debug/examples'):
        for file in sorted(folder.iterdir()):
            if not file.is_file() or file.suffix in ('.d','.rlib','.rmeta'):
                continue
            if not re.match(r'(operator_xr-|liboperator_xr\.so$|lib_native\.so$|blueprint_docs_examples-|public_surface-|session_contract-|session_driver(?:-|$)|xr_bridge-)',file.name):
                continue
            with file.open('rb') as f:
                if f.read(4) != b'\x7fELF': continue
            objects.append(file)
    if not objects: raise SystemExit('No instrumented SDK objects found')
    for i, obj in enumerate(objects):
        base=[llvm,'export',str(obj),f'-instr-profile={target}/rust.profdata']
        raw=subprocess.check_output(base,text=True)
        (exports/f'{i:02d}-{obj.name}.json').write_text(raw)
        data=json.loads(raw)
        for unit in data['data']:
            functions.extend(unit['functions'])
            for file in unit['files']:
                entry=totals.setdefault(file['filename'],{'lines':{},'branches':{}})
                merge_branches(entry['branches'], file['branches'])
        lcov=subprocess.check_output(base+['-format=lcov'],text=True)
        (exports/f'{i:02d}-{obj.name}.lcov').write_text(lcov)
        filename=None
        for line in lcov.splitlines():
            if line.startswith('SF:'): filename=line[3:]
            elif line.startswith('DA:'):
                number,count,*_=line[3:].split(',')
                lines=totals.setdefault(filename,{'lines':{},'branches':{}})['lines']
                merge_lines(lines, [(int(number), int(count))])
    files=[]
    for filename, values in totals.items():
        summary={}
        for metric, hits in values.items():
            count=len(hits); covered=sum(hits.values())
            summary[metric]={'count':count,'covered':covered,'notcovered':count-covered,
                             'percent':100*covered/count if count else 0}
        files.append({'filename':filename,'summary':summary,
                      'uncovered_lines':[n for n, hit in values['lines'].items() if not hit],
                      'uncovered_branches':[list(n) for n, hit in values['branches'].items() if not hit]})
    result={'type':'operator.source-location-union','version':1,'objects':[str(p) for p in objects],
            'data':[{'files':files,'functions':functions}]}
    (out/'rust.json').write_text(json.dumps(result)+'\n')

if __name__ == '__main__': main()
