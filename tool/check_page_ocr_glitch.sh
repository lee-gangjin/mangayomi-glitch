#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
framework="$(dirname "$(realpath "$(command -v flutter)")")/cache/artifacts/engine/darwin-x64/FlutterMacOS.xcframework/macos-arm64_x86_64"
sed '/bitmap.draw(decoded/i\
    print("pixel bytes", (page.map { $0.bytesPerRow * $0.height } ?? 0) + bitmap.bytesPerRow * bitmap.height)\
    precondition(page == nil)
' native_glitch/apple/PageOcrGlitch.swift > "$dir/main.swift"
cat tool/check_page_ocr_glitch.swift >> "$dir/main.swift"
swiftc "$dir/main.swift" native_glitch/apple/CoreMLUpscaleGlitch.swift -F "$framework" -Xlinker -rpath -Xlinker "$framework" -o "$dir/check"
"$dir/check"
if command -v kotlinc >/dev/null; then
  sed -n "/private var page[:P]/p; /private fun image(/,/^    }/p" android/app/src/main/kotlin/com/kodjodevf/mangayomi/PageOcrGlitch.kt > "$dir/Main.kt"
  cat tool/check_page_ocr_glitch.kt >> "$dir/Main.kt"
  kotlinc "$dir/Main.kt" -include-runtime -d "$dir/check.jar"
  java -jar "$dir/check.jar"
fi
