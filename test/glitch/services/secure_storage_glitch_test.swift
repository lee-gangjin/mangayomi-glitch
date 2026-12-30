import Foundation
import Security

private final class FakeSecretsGlitch: SecretStoreGlitch {
  var values: [String: String] = [:]
  var protectedValue: String?
  var protectedError: OSStatus?
  var readErrors: [String: OSStatus] = [:]
  var writeError: OSStatus?
  var ignoreWrite = false
  var failVerification = false
  var failNodes = false
  var reads: [String] = []
  var writes = 0
  var lists = 0

  func read(_ key: String, protected: Bool) throws -> String? {
    reads.append(protected ? "protected:\(key)" : key)
    if protected {
      if let protectedError { throw SecretStorageErrorGlitch(status: protectedError) }
      return protectedValue
    }
    if let status = readErrors[key] { throw SecretStorageErrorGlitch(status: status) }
    if key == SecretBundleGlitch.key && failVerification && writes > 0 {
      throw SecretStorageErrorGlitch(status: errSecInteractionNotAllowed)
    }
    return values[key]
  }

  func write(_ key: String, value: String) throws {
    writes += 1
    if let writeError { throw SecretStorageErrorGlitch(status: writeError) }
    if !ignoreWrite { values[key] = value }
  }

  func nodeKeys() throws -> [String] {
    lists += 1
    if failNodes { throw SecretStorageErrorGlitch(status: errSecNotAvailable) }
    return values.keys.filter { $0.hasPrefix("glitch_exit_node_") }
  }

  var saved: [String: Any] {
    try! JSONSerialization.jsonObject(with: Data(values[SecretBundleGlitch.key]!.utf8)) as! [String: Any]
  }
}

@main
struct SecureStorageGlitchTests {
  static func require(_ body: @autoclosure () throws -> Bool) {
    do { let value = try body(); precondition(value) }
    catch { preconditionFailure("unexpected storage error") }
  }

  static func fails(_ body: () throws -> Void) {
    do { try body(); preconditionFailure("expected storage failure") }
    catch { precondition(error is SecretStorageErrorGlitch) }
  }

  static func main() throws {
    if CommandLine.arguments.contains("--keychain") {
      try isolatedKeychain()
      return
    }
    let token = "glitch_assistant_token", account = "glitch_live_sync_v1", node = "glitch_exit_node_fixture"
    let fake = FakeSecretsGlitch()
    fake.values = [token: "fixture-token", node: "fixture-wireguard", "unrelated": "untouched"]
    let original = fake.values
    let store = SecretBundleGlitch(store: fake)
    require(try store.read(token) == "fixture-token")
    require(try store.read(node) == "fixture-wireguard")
    require(try store.read(account) == nil)
    require(original.allSatisfy { fake.values[$0.key] == $0.value })
    require(fake.saved["migrated"] as? Bool == true)
    let migrated = fake.saved["values"] as! [String: Any]
    require(migrated.count == SecretBundleGlitch.keys.count + 1)
    require(migrated[account] is NSNull && migrated["unrelated"] == nil)

    fake.reads = []; fake.lists = 0
    let restarted = SecretBundleGlitch(store: fake)
    for key in SecretBundleGlitch.keys + [node] { _ = try restarted.read(key) }
    let gemini = "glitch_ai_api_key_gemini"
    require(try restarted.read(gemini) == nil)
    try restarted.write(gemini, value: "fixture")
    try restarted.write(token, value: "replacement")
    try restarted.write(node, value: nil)
    require(try restarted.read(node) == nil)
    require(fake.reads == [SecretBundleGlitch.key] && fake.lists == 0)
    require(fake.values[node] == original[node])
    let afterDelete = SecretBundleGlitch(store: fake)
    require(try afterDelete.read(gemini) == "fixture")
    try afterDelete.write(gemini, value: nil)
    require(try SecretBundleGlitch(store: fake).read(gemini) == nil)
    require(try afterDelete.read(node) == nil)
    require(try afterDelete.read(token) == "replacement")

    let failedRead = FakeSecretsGlitch()
    failedRead.values[token] = "preserved"
    failedRead.readErrors[token] = errSecInteractionNotAllowed
    let partial = SecretBundleGlitch(store: failedRead)
    require(try partial.read(account) == nil)
    fails { _ = try partial.read(token) }
    fails { try partial.write(token, value: "must-not-overwrite") }
    require(failedRead.values[token] == "preserved")
    require((failedRead.saved["values"] as! [String: Any])[token] == nil)
    require(failedRead.saved["migrated"] as? Bool == false)
    require(failedRead.reads.filter { $0 == token }.count == 1)
    failedRead.readErrors = [:]
    require(try SecretBundleGlitch(store: failedRead).read(token) == "preserved")
    require(failedRead.saved["migrated"] as? Bool == true)

    for status in [errSecInteractionNotAllowed, errSecAuthFailed] {
      let denied = FakeSecretsGlitch()
      denied.readErrors[SecretBundleGlitch.key] = status
      let store = SecretBundleGlitch(store: denied)
      fails { _ = try store.read(token) }
      fails { try store.write(token, value: "must-not-write") }
      require(denied.writes == 0 && denied.reads == [SecretBundleGlitch.key])
    }
    for corrupt in ["not-json-fixture", "{}", "[]",
                    "{\"version\":2,\"migrated\":false,\"values\":{}}",
                    "{\"version\":1,\"migrated\":true,\"values\":{}}",
                    "{\"version\":1,\"migrated\":false,\"values\":{\"x\":42}}"] {
      let broken = FakeSecretsGlitch()
      broken.values[SecretBundleGlitch.key] = corrupt
      let store = SecretBundleGlitch(store: broken)
      fails { _ = try store.read(token) }
      fails { try store.write(token, value: "must-not-write") }
      require(broken.writes == 0 && broken.values[SecretBundleGlitch.key] == corrupt)
    }

    for failure in 0..<3 {
      let broken = FakeSecretsGlitch()
      broken.values[token] = "original"
      if failure == 0 { broken.writeError = errSecAuthFailed }
      if failure == 1 { broken.ignoreWrite = true }
      if failure == 2 { broken.failVerification = true }
      let store = SecretBundleGlitch(store: broken)
      require(try store.read(token) == "original")
      fails { try store.write(token, value: "new") }
      fails { try store.write(token, value: nil) }
      require(broken.values[token] == "original" && broken.writes == 1)
      broken.writeError = nil; broken.ignoreWrite = false; broken.failVerification = false
      require(try SecretBundleGlitch(store: broken).read(token) == "original")
    }

    let changed = FakeSecretsGlitch()
    changed.values[token] = "old"
    _ = try SecretBundleGlitch(store: changed).read(token)
    let saved = changed.values[SecretBundleGlitch.key]
    let storeBeforeFailure = SecretBundleGlitch(store: changed)
    require(try storeBeforeFailure.read(token) == "old")
    changed.writeError = errSecAuthFailed
    fails { try storeBeforeFailure.write(token, value: "new") }
    require(try storeBeforeFailure.read(token) == "old")
    require(changed.values[SecretBundleGlitch.key] == saved)

    for status: OSStatus? in [nil, -34018, errSecAuthFailed] {
      let protected = FakeSecretsGlitch()
      protected.protectedValue = "protected-session"
      protected.protectedError = status
      let store = SecretBundleGlitch(store: protected)
      if status == errSecAuthFailed {
        fails { _ = try store.read(account) }
        require((protected.saved["values"] as! [String: Any])[account] == nil)
      } else {
        require(try store.read(account) == (status == nil ? "protected-session" : nil))
      }
      require(protected.protectedValue == "protected-session")
    }

    let unlisted = FakeSecretsGlitch()
    unlisted.values[node] = "node-config"
    unlisted.failNodes = true
    let incomplete = SecretBundleGlitch(store: unlisted)
    _ = try incomplete.read(token)
    fails { _ = try incomplete.read(node) }
    require(unlisted.saved["migrated"] as? Bool == false)
    unlisted.failNodes = false
    require(try SecretBundleGlitch(store: unlisted).read(node) == "node-config")

    let concurrent = FakeSecretsGlitch()
    _ = try SecretBundleGlitch(store: concurrent).read(token)
    concurrent.reads = []
    let shared = SecretBundleGlitch(store: concurrent)
    DispatchQueue.concurrentPerform(iterations: 50) { index in
      let key = "glitch_exit_node_\(index)"
      try! shared.write(key, value: "fixture-\(index)")
      let value = try! shared.read(key)
      require(value == "fixture-\(index)")
    }
    let savedConcurrent = concurrent.saved["values"] as! [String: Any]
    for index in 0..<50 { require(savedConcurrent["glitch_exit_node_\(index)"] as? String == "fixture-\(index)") }
    require(concurrent.reads == [SecretBundleGlitch.key])
    print("PASS: migration, failures, corruption, verification, tombstones, restart, protected fallback, nodes, concurrent writes")
  }

  static func isolatedKeychain() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    require(SecKeychainSetUserInteractionAllowed(false) == errSecSuccess)
    let password = UUID().uuidString
    var keychain: SecKeychain?
    let status = password.withCString { bytes in
      SecKeychainCreate(directory.appendingPathComponent("fixture.keychain").path,
                        UInt32(password.utf8.count), bytes, false, nil, &keychain)
    }
    require(status == errSecSuccess && keychain != nil)
    defer { require(SecKeychainDelete(keychain!) == errSecSuccess) }
    let raw = KeychainSecretStoreGlitch(keychain: keychain)
    for key in SecretBundleGlitch.keys { try raw.write(key, value: "fixture-\(key)") }
    try raw.write("glitch_exit_node_fixture", value: "fixture-node")
    let bundle = SecretBundleGlitch(store: raw)
    for key in SecretBundleGlitch.keys { require(try bundle.read(key) == "fixture-\(key)") }
    require(try bundle.read("glitch_exit_node_fixture") == "fixture-node")
    let restarted = SecretBundleGlitch(store: raw)
    try restarted.write("glitch_assistant_token", value: "replacement")
    try restarted.write("glitch_exit_node_fixture", value: nil)
    require(try SecretBundleGlitch(store: raw).read("glitch_assistant_token") == "replacement")
    require(try SecretBundleGlitch(store: raw).read("glitch_exit_node_fixture") == nil)
    for key in SecretBundleGlitch.keys { require(try raw.read(key) == "fixture-\(key)") }
    require(try raw.read("glitch_exit_node_fixture") == "fixture-node")
    require(SecKeychainLock(keychain!) == errSecSuccess)
    let locked = SecretBundleGlitch(store: raw)
    fails { _ = try locked.read("glitch_assistant_token") }
    fails { try locked.write("glitch_assistant_token", value: "must-not-write") }
    require(password.withCString { SecKeychainUnlock(keychain!, UInt32(password.utf8.count), $0, true) } == errSecSuccess)
    require(try SecretBundleGlitch(store: raw).read("glitch_assistant_token") == "replacement")
    print("PASS: isolated real keychain migration, update, tombstones, original retention and locked-keychain protection; UI disabled")
  }
}
