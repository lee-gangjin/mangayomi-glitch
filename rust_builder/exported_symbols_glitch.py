#!/usr/bin/env python3
import json
import re
import subprocess
import sys
from pathlib import Path


def symbols(path):
    out = subprocess.run(['xcrun', 'nm', '-gUj', path],
                         capture_output=True, text=True).stdout
    return {line[1:] for line in out.splitlines() if line.startswith('_')}


def main():
    archive, mode, target = sys.argv[1:]
    root = Path(__file__).resolve().parent.parent
    config = json.loads((root / '.dart_tool/package_config.json').read_text())
    bridge = next(p['rootUri'] for p in config['packages']
                  if p['name'] == 'flutter_rust_bridge')
    literals = set()
    for lib in [root / 'lib', Path(bridge.removeprefix('file://')) / 'lib']:
        for file in lib.rglob('*.dart'):
            literals.update(re.findall(r"\(\s*'(\w+)',?\s*\)", file.read_text()))
    wanted = sorted(literals & symbols(archive))
    if len(wanted) < 30:
        raise SystemExit(f'Only {len(wanted)} Rust symbols found for Dart lookups')
    if mode == '--write':
        Path(target).write_text(''.join(f'_{name}\n' for name in wanted))
        return
    missing = set(wanted) - symbols(target)
    print(f'{len(wanted) - len(missing)}/{len(wanted)} Rust symbols Dart looks up are exported')
    if missing:
        raise SystemExit('Missing Rust exports: ' + ' '.join(sorted(missing)))


if __name__ == '__main__':
    main()
