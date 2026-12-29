import argparse
import hashlib
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]
MODELS = {
    1: ('waifu2x', 'waifu2x-upconv7-art'),
    2: ('anime4k', 'anime4k-x2-s'),
    3: ('realcugan', 'realcugan-x2-conservative'),
    4: ('realesrgan', 'realesr-animevideov3-x2'),
    8: ('janai-span', 'janai-span-x2'),
}


def build(output):
    output.mkdir(parents=True, exist_ok=True)
    catalog = {}
    for platform in ('desktop', 'android', 'apple'):
        for mode, (name, stem) in MODELS.items():
            files = {}
            for ext in (('.onnx',) if mode == 2 else ('.param', '.bin', '.onnx') if mode == 1 else ('.param', '.bin')):
                source = ROOT / 'rust/models_glitch' / (stem + ext)
                files[source.name] = source
            license_name = 'mangajanai' if mode == 8 else name
            files['LICENSE.txt'] = ROOT / 'assets' / (license_name + '_license_glitch.txt')
            if platform != 'desktop' and mode != 2:
                for model in ([name, name + '-stats'] if mode == 3 else [name]):
                    if platform == 'android':
                        source = ROOT / 'assets/npu_glitch' / (model + '.onnx')
                        files['neural/' + source.name] = source
                    else:
                        base = ROOT / 'assets/coreml_glitch'
                        for source in sorted((base / (model + '.mlmodelc')).rglob('*')):
                            if source.is_file():
                                files['neural/' + source.relative_to(base).as_posix()] = source
            filename = f'{platform}-{mode}.zip'
            entries = {}
            with zipfile.ZipFile(output / filename, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
                for path, source in sorted(files.items()):
                    info = zipfile.ZipInfo(path, (2026, 1, 1, 0, 0, 0))
                    info.compress_type = zipfile.ZIP_DEFLATED
                    data = source.read_bytes()
                    archive.writestr(info, data)
                    entries[path] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
                    del data
            data = (output / filename).read_bytes()
            catalog[f'{platform}-{mode}'] = {
                'size': len(data), 'sha256': hashlib.sha256(data).hexdigest(),
                'files': entries,
            }
    return catalog


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    catalog = build(args.output)
    (args.output / 'manifest.json').write_text(json.dumps(catalog, indent=2) + '\n')
    frozen = json.loads((ROOT / 'tool/upscale_models_v1_glitch.json').read_text())
    assert catalog == frozen, 'Published v1 packages must remain unchanged for 0.9.329 clients'
    print(f'{len(catalog)} reproducible model packages')
