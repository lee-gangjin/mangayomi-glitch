#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
check_dir=$(mktemp -d)
trap 'rm -rf "$check_dir"' EXIT
swiftc ios/Runner/BackgroundDownloadPathGlitch.swift \
  tool/test_ios_download_paths_glitch.swift -o "$check_dir/paths"
"$check_dir/paths"
swiftc ios/Runner/DownloadActivityStateGlitch.swift \
  ios/Runner/BackgroundDownloadRetryGlitch.swift \
  tool/test_download_activity_glitch.swift -o "$check_dir/activity"
"$check_dir/activity"
swiftc ios/Runner/BackgroundDownloadFileGlitch.swift \
  tool/test_ios_download_files_glitch.swift -o "$check_dir/files"
"$check_dir/files"

python3 tool/test_ios_download_runtime_glitch.py

swiftc ios/Runner/BackgroundDownloadStoreGlitch.swift \
  tool/test_ios_download_store_glitch.swift -o "$check_dir/store"
"$check_dir/store"

archive_dir=$(mktemp -d)
swiftc -parse-as-library ios/Runner/BackgroundDownloadArchiveGlitch.swift \
  ios/Runner/BackgroundDownloadFileGlitch.swift tool/test_ios_download_archive_glitch.swift -o "$check_dir/archive"
"$check_dir/archive" "$archive_dir" "$archive_dir/out/chapter.cbz"
python3 - "$archive_dir" <<'PY'
import struct, sys, zipfile
root = sys.argv[1]
archive = zipfile.ZipFile(root + '/out/chapter.cbz')
assert archive.testzip() is None
with open(archive.filename, 'rb') as stream:
    for entry in archive.infolist():
        stream.seek(entry.header_offset + 14)
        assert struct.unpack('<III', stream.read(12)) == (entry.CRC, entry.compress_size, entry.file_size)
assert archive.read('ComicInfo.xml') == b'<ComicInfo><Title>t</Title></ComicInfo>'
names = archive.namelist()
assert names == [f'{i:04d}.jpg' for i in range(1, 11)] + ['ComicInfo.xml'], names
for name in names[:-1]:
    assert archive.read(name) == open(root + '/' + name, 'rb').read(), name
assert all(info.compress_type == zipfile.ZIP_STORED for info in archive.infolist())
print('archive verified')
PY
rm -rf "$archive_dir"

merge_dir=$(mktemp -d)
swiftc -parse-as-library ios/Runner/BackgroundDownloadArchiveGlitch.swift \
  tool/test_ios_download_merge_glitch.swift -o "$check_dir/merge"
"$check_dir/merge" "$merge_dir"
rm -rf "$merge_dir"

swiftc ios/Runner/BackgroundDownloadStoreGlitch.swift \
  tool/test_ios_download_checkpoint_glitch.swift -o "$check_dir/checkpoint"
"$check_dir/checkpoint"
