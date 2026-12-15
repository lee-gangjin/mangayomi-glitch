#!/bin/sh
set -eu
app=$1
test -d "$app"
find "$app" -type f ! -name 'Mangayomi Glitch Secrets' | while IFS= read -r file; do
  case $(file -b "$file") in
    Mach-O*) xcrun strip -x -no_code_signature_warning "$file" ;;
  esac
done
if [ -d "$app/Contents" ]; then
  codesign --force --deep --preserve-metadata=identifier,entitlements --sign - "$app"
else
  for framework in "$app"/Frameworks/*.framework; do
    if [ -d "$framework/_CodeSignature" ]; then
      codesign --force --preserve-metadata=identifier --sign - "$framework"
    fi
  done
fi
