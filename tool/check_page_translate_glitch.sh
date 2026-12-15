#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
cat >"$d/host.swift" <<'SWIFT'
import SwiftUI
import Translation
struct FakeSession {
  let sourceLanguage: Locale.Language? = .init(identifier: "ja")
  let targetLanguage: Locale.Language?
  func prepareTranslation() async throws { await Task.yield() }
  struct Reply { let targetText: String; let clientIdentifier: String? }
  func translations(from requests: [TranslationSession.Request]) async throws -> [Reply] {
    requests.map { Reply(targetText: targetLanguage!.languageCode!.identifier, clientIdentifier: $0.clientIdentifier) }
  }
}
struct FakeWindow { var contentView: NSView? }
let fakeApp = (keyWindow: Optional<FakeWindow>.none, windows: [FakeWindow]())
struct TranslationHostViewGlitch: View { var body: some View { EmptyView() } }
SWIFT
sed -n '/^final class TranslationHostGlitch:/,/^}/p' native_glitch/apple/PageTranslateGlitch.swift | sed 's/_ session: TranslationSession/_ session: FakeSession/;s/private var installed/var installed/;s/NSApp\./fakeApp./g' >>"$d/host.swift"
cat >>"$d/host.swift" <<'SWIFT'
@main struct Test {
  @MainActor static func main() async {
    let host = TranslationHostGlitch()
    host.installed = true
    var answers: [String] = []
    for language in ["ko", "ko", "en"] {
      host.translate(texts: ["x"], source: "ja", target: language) { answer, _ in answers.append(answer!.first!) }
    }
    await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
    for _ in 0..<2 {
      let session = FakeSession(targetLanguage: host.configuration?.target)
      async let first: Void = host.run(session)
      async let second: Void = host.run(session)
      _ = await (first, second)
    }
    print("languages", answers)
    let missing = TranslationHostGlitch()
    var failed = false
    missing.translate(texts: [], source: "ja", target: "ko") { _, error in failed = error != nil }
    await withCheckedContinuation { c in DispatchQueue.main.async { c.resume() } }
    print("install error", failed, "configuration nil", missing.configuration == nil)
    if answers != ["ko","ko","en"] || !failed || missing.configuration != nil { exit(1) }
  }
}
SWIFT
swiftc -parse-as-library "$d/host.swift" -o "$d/host"
"$d/host"
