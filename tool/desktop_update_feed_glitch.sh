#!/bin/sh
set -eu
directory=$1
base=${2%/}
packages='{}'
for platform in macos windows linux; do
  suffix=$platform
  test "$platform" != windows || suffix=windows-x64
  extension=zip
  if test "$platform" = linux; then suffix=linux-x86_64; extension=AppImage; fi
  set -- "$directory"/mangayomi-glitch-*-$suffix.$extension
  test "$#" = 1 && test -f "$1"
  size=$(wc -c < "$1" | tr -d ' ')
  if command -v sha256sum >/dev/null; then hash=$(sha256sum "$1"); else hash=$(shasum -a 256 "$1"); fi
  packages=$(jq -n --argjson packages "$packages" --arg platform "$platform" --arg url "$base/$(basename "$1")" --arg hash "${hash%% *}" --argjson size "$size" \
    '$packages + {($platform): {url: $url, size: $size, sha256: $hash}}')
done
printf '%s\n' "$packages"
