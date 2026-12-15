import hashlib
import http.client
import os
from pathlib import Path
import shutil
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def download(url, destination, digest, algorithm='sha256', *, headers=None, size=None):
    destination = Path(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)

    def matches(path):
        if size is not None and path.stat().st_size != size:
            return False
        checksum = hashlib.new(algorithm)
        with path.open('rb') as source:
            for block in iter(lambda: source.read(1024 * 1024), b''):
                checksum.update(block)
        return checksum.hexdigest() == digest

    if destination.exists() and matches(destination):
        return destination
    for attempt in range(4):
        temporary = None
        try:
            request_url = url + (('&' if '?' in url else '?') + 'download=1' if attempt % 2 else '')
            request = Request(request_url, headers=headers) if headers else request_url
            print(f'Downloading {url} (attempt {attempt + 1}/4)', flush=True)
            with urlopen(request, timeout=120) as response:
                with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as output:
                    temporary = Path(output.name)
                    shutil.copyfileobj(response, output)
            if not matches(temporary):
                raise ValueError(f'Checksum mismatch: {url}')
            os.replace(temporary, destination)
            return destination
        except HTTPError as error:
            if error.code not in {408, 429, 500, 502, 503, 504} or attempt == 3:
                raise
        except (URLError, TimeoutError, ConnectionError, http.client.IncompleteRead, ValueError):
            if attempt == 3:
                raise
        finally:
            if temporary is not None:
                temporary.unlink(missing_ok=True)
        time.sleep(2 ** attempt)


def prepare_media(platform, root):
    if platform == 'android':
        base = 'https://codeflation.com/api/v4/projects/335/packages/generic/libmpv-android-video-build/0.42.0-glitch.1/'
        directory = root / 'build/media_kit_libs_android_video/v1.1.5'
        files = [(base + f'default-{arch}.jar', digest) for arch, digest in [
            ('arm64-v8a', '5ac98c964f8a0179440db3fcece026de'),
            ('armeabi-v7a', '7ee70040982ac9e1eb4005b0c524ae81'),
            ('x86_64', 'a46f9fe7fcb5a66ac9853cb0ba10e5d0'),
            ('x86', 'eae4790efa7f1eb25544d564e0285883'),
        ]]
    elif platform == 'windows':
        directory = root / 'build/windows/x64'
        files = [
            ('https://codeflation.com/api/v4/projects/335/packages/generic/libmpv-windows/0.42.0/libmpv-v0.42.0-x86_64-w64-mingw32-lgpl.zip', 'c6f44ecefba91098e1c94fd0ce665060'),
            ('https://github.com/alexmercerind/flutter-windows-ANGLE-OpenGL-ES/releases/download/v1.0.1/ANGLE.7z', 'e866f13e8d552348058afaafe869b1ed'),
        ]
    else:
        raise ValueError(platform)
    directory.mkdir(parents=True, exist_ok=True)
    for url, digest in files:
        cached = download(url, root / '.dart_tool/build_dependencies_glitch' / digest, digest, 'md5')
        shutil.copyfile(cached, directory / url.rsplit('/', 1)[1])


if __name__ == '__main__':
    prepare_media(sys.argv[1], Path(__file__).resolve().parents[1])
