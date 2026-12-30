import argparse
import hashlib
from pathlib import Path
import subprocess
import tempfile
import zipfile


LIBRARIES = {
    'arm64-v8a': ('aarch64-linux-android', '5a04ad3fbbb702ac73f453a801173a71bdbf761c6fd4dd52ad3a734164f98f84'),
    'armeabi-v7a': ('arm-linux-androideabi', 'a3dc106d2d7eaf1b1f78e8057f14a94e1124603d12a250d454a3aee0e9ac46bb'),
}


def inspect(readelf, path):
    output = subprocess.check_output([str(readelf), '-d', '--dyn-syms', '-W', str(path)], text=True)
    exports, imports, needed = set(), set(), []
    for line in output.splitlines():
        if '(NEEDED)' in line:
            needed.append(line.split('[')[1].split(']')[0])
        fields = line.split()
        if len(fields) >= 8 and fields[0].rstrip(':').isdigit():
            name = fields[7].split('@')[0]
            if fields[6] != 'UND':
                exports.add(name)
            elif fields[4] == 'GLOBAL':
                imports.add(name)
    return exports, imports, needed


def check(apk, ndk):
    host = next((ndk / 'toolchains/llvm/prebuilt').iterdir())
    readelf = host / 'bin/llvm-readelf'
    with tempfile.TemporaryDirectory(prefix='glitch-mpv-check-') as directory, zipfile.ZipFile(apk) as archive:
        for abi, (triple, expected) in LIBRARIES.items():
            data = archive.read(f'lib/{abi}/libmpv.so')
            digest = hashlib.sha256(data).hexdigest()
            if digest != expected:
                raise ValueError(f'{abi}: unexpected libmpv SHA-256 {digest}')
            library = Path(directory) / 'libmpv.so'
            library.write_bytes(data)
            _, imports, pending = inspect(readelf, library)
            exports, seen = set(), set()
            while pending:
                name = pending.pop()
                if name in seen:
                    continue
                seen.add(name)
                defined, _, dependencies = inspect(readelf, host / 'sysroot/usr/lib' / triple / '24' / name)
                exports.update(defined)
                pending.extend(dependencies)
            missing = imports - exports
            if missing:
                raise ValueError(f'{abi}: unresolved API24 symbols: {sorted(missing)}')
            headers = subprocess.check_output([str(readelf), '-lW', str(library)], text=True)
            alignments = [int(line.split()[-1], 16) for line in headers.splitlines() if line.strip().startswith('LOAD ')]
            alignment = 16384 if abi == 'arm64-v8a' else 4096
            if not alignments or any(value < alignment for value in alignments):
                raise ValueError(f'{abi}: libmpv is not aligned for 16KB pages')
            print(f'{apk}: {abi} SHA-256={digest}, API24 symbols closed, alignment={alignment}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--ndk', required=True, type=Path)
    parser.add_argument('apk', nargs='+', type=Path)
    args = parser.parse_args()
    for apk in args.apk:
        check(apk, args.ndk)
