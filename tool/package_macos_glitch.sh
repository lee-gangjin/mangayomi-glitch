#!/bin/sh
set -eu
app=$1
output=$2
test -d "$app/Contents"
test ! -e "$output"
staging=$(mktemp -d)
trap 'rm -rf "$staging"' EXIT HUP INT TERM
ditto "$app" "$staging/$(basename "$app")"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname "Mangayomi Glitch" -srcfolder "$staging" \
  -format ULMO -fs HFS+ "$output"
hdiutil verify "$output"
