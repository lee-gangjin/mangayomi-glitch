import Foundation
import Security

struct HelperSecretStoreGlitch: SecretStoreGlitch {
  static let name = "Mangayomi Glitch Secrets"
  let url: URL

  init?() {
    guard let url = Foundation.Bundle.main.url(forAuxiliaryExecutable: Self.name) else { return nil }
    self.url = url
    guard (try? run(["check"])) != nil else { return nil }
  }

  private func run(_ arguments: [String], input: String = "") throws -> String? {
    let process = Process()
    let stdin = Pipe(), output = Pipe()
    process.executableURL = url
    process.arguments = arguments
    process.standardInput = stdin
    process.standardOutput = output
    try process.run()
    try stdin.fileHandleForWriting.write(contentsOf: Data(input.utf8))
    try stdin.fileHandleForWriting.close()
    let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    switch (process.terminationReason, process.terminationStatus) {
    case (.exit, 0): return text
    case (.exit, 2): return nil
    default: throw SecretStorageErrorGlitch(status: OSStatus(text) ?? errSecNotAvailable)
    }
  }

  func read(_ key: String, protected: Bool) throws -> String? {
    try run(["read", key, protected ? "1" : "0"])
  }

  func write(_ key: String, value: String) throws { _ = try run(["write", key], input: value) }

  func nodeKeys() throws -> [String] {
    (try run(["list"]) ?? "").split(separator: "\n").map(String.init)
  }
}

final class SecretBundleGlitch {
  static let key = "glitch_macos_secrets_v1"
  static let keys = [
    "glitch_live_sync_v1", "glitch_e2ee_sync",
    "glitch_ai_api_key_openai", "glitch_ai_api_key_claude",
    "glitch_ai_api_key_openai_compatible", "glitch_assistant_token",
    "glitch_exit_assistant_key", "backup_encryption_password",
    "sync_identity", "sync_host_paired_devices", "sync_host_port",
  ]

  private struct Bundle: Codable {
    var version = 1
    var migrated = false
    var values: [String: String?] = [:]
  }

  private let store: SecretStoreGlitch
  private let lock = NSLock()
  private var loaded = false
  private var loadFailure: Error?
  private var writeFailure: Error?
  private var failures: [String: Error] = [:]
  private var bundle = Bundle()

  init(store: SecretStoreGlitch = HelperSecretStoreGlitch() as SecretStoreGlitch? ?? KeychainSecretStoreGlitch()) { self.store = store }

  func read(_ key: String) throws -> String? {
    lock.lock(); defer { lock.unlock() }
    try load()
    return try value(key)
  }

  func write(_ key: String, value: String?) throws {
    lock.lock(); defer { lock.unlock() }
    try load()
    _ = try self.value(key)
    if let writeFailure { throw writeFailure }
    if bundle.values.keys.contains(key), bundle.values[key]! == value { return }
    var next = bundle
    next.values.updateValue(value, forKey: key)
    try save(next, verify: false)
    bundle = next
  }

  private func value(_ key: String) throws -> String? {
    if let failure = failures[key] { throw failure }
    if let value = bundle.values[key] { return value }
    if !bundle.migrated { throw SecretStorageErrorGlitch(status: errSecNotAvailable) }
    return nil
  }

  private func legacy(_ key: String) throws -> String? {
    if let value = try store.read(key, protected: false) { return value }
    if key != "glitch_live_sync_v1" { return nil }
    do { return try store.read(key, protected: true) }
    catch let error as SecretStorageErrorGlitch where error.status == -34018 { return nil }
  }

  private func load() throws {
    if loaded {
      if let loadFailure { throw loadFailure }
      return
    }
    loaded = true
    do {
      if let raw = try store.read(Self.key, protected: false) {
        guard let parsed = try? JSONDecoder().decode(Bundle.self, from: Data(raw.utf8)), parsed.version == 1,
              !parsed.migrated || Self.keys.allSatisfy({ parsed.values.keys.contains($0) }) else {
          throw SecretStorageErrorGlitch(status: errSecDecode)
        }
        bundle = parsed
      }
    } catch {
      loadFailure = error
      throw error
    }
    if bundle.migrated { return }
    var next = bundle
    var keys = Self.keys
    var listed = true
    do { keys += try store.nodeKeys() }
    catch { listed = false }
    for key in Set(keys) where !next.values.keys.contains(key) {
      do { next.values.updateValue(try legacy(key), forKey: key) }
      catch { failures[key] = error }
    }
    next.migrated = listed && failures.isEmpty
    if next.values.count == bundle.values.count && next.migrated == bundle.migrated { return }
    do { try save(next, verify: true) }
    catch { writeFailure = error; next.migrated = false }
    bundle = next
  }

  private func save(_ next: Bundle, verify: Bool) throws {
    do {
      let raw = String(decoding: try JSONEncoder().encode(next), as: UTF8.self)
      try store.write(Self.key, value: raw)
      if verify, try store.read(Self.key, protected: false) != raw {
        throw SecretStorageErrorGlitch(status: errSecDecode)
      }
    } catch {
      writeFailure = error
      throw error
    }
  }
}
