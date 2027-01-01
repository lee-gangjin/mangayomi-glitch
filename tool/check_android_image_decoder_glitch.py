import argparse
import os
from pathlib import Path
import subprocess
import uuid
import zipfile


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--apk', required=True, type=Path)
    parser.add_argument('--sdk', required=True, type=Path)
    parser.add_argument('--ndk', required=True, type=Path)
    parser.add_argument('--serial', required=True)
    parser.add_argument('--adb-port', required=True)
    parser.add_argument('--output', required=True, type=Path)
    args = parser.parse_args()
    root = Path(__file__).resolve().parent.parent
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    adb = [str(args.sdk / 'platform-tools/adb'), '-P', args.adb_port, '-s', args.serial]
    qemu = subprocess.check_output([*adb, 'shell', 'getprop', 'ro.kernel.qemu'], text=True).strip()
    if qemu != '1':
        raise SystemExit('Use a dedicated disposable Android emulator')
    abi = subprocess.check_output([*adb, 'shell', 'getprop', 'ro.product.cpu.abi'], text=True).strip()
    targets = {'arm64-v8a': 'aarch64-linux-android24', 'armeabi-v7a': 'armv7a-linux-androideabi24'}
    if abi not in targets:
        raise SystemExit('Use an ARM emulator matching a packaged APK ABI')
    host = next((args.ndk / 'toolchains/llvm/prebuilt').iterdir())
    toolchain = host / 'bin'
    java = Path(os.environ['JAVA_HOME']) / 'bin'
    platform = max((args.sdk / 'platforms').glob('android-*/android.jar'), key=lambda path: tuple(int(n) for n in path.parent.name.removeprefix('android-').split('.')))
    build_tools = max((args.sdk / 'build-tools').iterdir(), key=lambda path: tuple(int(n) for n in path.name.split('.')))
    classes = output / 'classes'
    dex = output / 'dex'
    classes.mkdir(exist_ok=True)
    dex.mkdir(exist_ok=True)
    subprocess.run([str(java / 'javac'), '-source', '8', '-target', '8', '-Xlint:-options', '-cp', str(platform), '-d', str(classes), str(root / 'tool/AndroidImageDecoderTest.java')], check=True)
    subprocess.run([str(build_tools / 'd8'), '--min-api', '24', '--lib', str(platform), '--output', str(dex), str(classes / 'AndroidImageDecoderTest.class')], check=True)
    bridge = output / 'test.so'
    subprocess.run([str(toolchain / (targets[abi] + '-clang++')), '-std=c++17', '-fPIC', '-shared', '-static-libstdc++', '-Wl,--no-undefined', '-Wl,-z,max-page-size=16384', str(root / 'tool/test_android_image_decoder_glitch.cpp'), '-ldl', '-o', str(bridge)], check=True)
    decoder = output / 'decoder.so'
    with zipfile.ZipFile(args.apk) as apk:
        decoder.write_bytes(apk.read(f'lib/{abi}/libsubsampling_scale_image_view.so'))
    remote = '/data/local/tmp/glitch-decoder-' + uuid.uuid4().hex
    subprocess.run([*adb, 'shell', 'mkdir', remote], check=True)
    for source, name in [(decoder, 'decoder.so'), (bridge, 'test.so'), (dex / 'classes.dex', 'classes.dex')]:
        subprocess.run([*adb, 'push', str(source), remote + '/' + name], check=True)
    command = f'CLASSPATH={remote}/classes.dex app_process /system/bin AndroidImageDecoderTest {remote}/decoder.so {remote}/test.so {remote}/fixtures'
    result = subprocess.run([*adb, 'shell', command], capture_output=True, text=True)
    (output / 'run.log').write_text(result.stdout + result.stderr)
    (output / 'remote-directory.txt').write_text(remote + '\n')
    print(result.stdout, end='')
    result.check_returncode()
    if 'ANDROID_DECODER_PASSED' not in result.stdout:
        raise SystemExit('Decoder assertions did not complete')


if __name__ == '__main__':
    main()
