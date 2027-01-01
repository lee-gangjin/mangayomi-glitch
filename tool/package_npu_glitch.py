import hashlib
from pathlib import Path
import re
import sys
import zipfile

from download_build_dependency_glitch import download

ROOT = Path(__file__).resolve().parents[1]
MAVEN = 'https://repo1.maven.org/maven2/'
AARS = {
    'com/microsoft/onnxruntime/onnxruntime-android-qnn/{ort}/onnxruntime-android-qnn-{ort}.aar':
        'cc4cfd72a47703aee65d8e6ce7448fa7488e3fff6556f9d6d354ec1687347cfd',
    'com/qualcomm/qti/qnn-runtime/{qnn}/qnn-runtime-{qnn}.aar':
        'ecb69bd6a7b1be4717ef10805199fb49ec6b60ca3f481d3068ed9605fba91d5b',
}
GPU_AARS = {
    'com/microsoft/onnxruntime/onnxruntime-android/{ort}/onnxruntime-android-{ort}.aar':
        'e97540ca78fe36f6fe2013f82843414fb843b6c7681fb04644cba5e1406662dd',
}
SKIP = re.compile(r'libQnn(Gpu|Dsp.*|HtpV6[68].*)\.so|libonnxruntime4j_jni\.so')


def pin(name):
    source = (ROOT / 'lib/services/upscale/npu_prepare_glitch.dart').read_text()
    return re.search(r"const " + name + r" =\s*'?([^';]+)'?;", source).group(1)


def build(output, gpu=False):
    versions = pin('gpuVersionsGlitch' if gpu else 'npuVersionsGlitch')
    ort, qnn = versions.split('-')
    files = {} if gpu else {path.name: path.read_bytes() for path in (ROOT / 'assets/npu_glitch').glob('*.onnx')}
    for path, digest in (GPU_AARS if gpu else AARS).items():
        aar = download(MAVEN + path.format(ort=ort, qnn=qnn), ROOT / '.dart_tool/build_dependencies_glitch' / digest, digest)
        with zipfile.ZipFile(aar) as source:
            for name in source.namelist():
                base = name.rsplit('/', 1)[-1]
                if name.startswith('jni/arm64-v8a/') and base.endswith('.so') and not SKIP.fullmatch(base):
                    files[base] = source.read(name)
    output.mkdir(parents=True, exist_ok=True)
    temporary = output / 'npu.zip'
    with zipfile.ZipFile(temporary, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in sorted(files.items()):
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            archive.writestr(info, data)
    data = temporary.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    target = temporary.rename(output / f'{versions}-{digest[:12]}.zip')
    print(f'{target.name}: {len(files)} files, size {len(data)}, sha256 {digest}')
    return len(data), digest


if __name__ == '__main__':
    for gpu, prefix in ((False, 'npu'), (True, 'gpu')):
        size, digest = build(Path(sys.argv[1]), gpu)
        assert (str(size), digest) == (pin(prefix + 'BundleSizeGlitch'), pin(prefix + 'BundleHashGlitch')), \
            f'The {prefix.upper()} bundle differs from the size and SHA-256 pinned in npu_prepare_glitch.dart'
