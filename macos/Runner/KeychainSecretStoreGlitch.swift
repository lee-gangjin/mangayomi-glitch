import Foundation
import Security

struct SecretStorageErrorGlitch: Error {
  let status: OSStatus
}

protocol SecretStoreGlitch {
  func read(_ key: String, protected: Bool) throws -> String?
  func write(_ key: String, value: String) throws
  func nodeKeys() throws -> [String]
}

struct KeychainSecretStoreGlitch: SecretStoreGlitch {
  var keychain: SecKeychain?

  private func query(_ key: String? = nil, protected: Bool = false) -> [String: Any] {
    var query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: "flutter_secure_storage_service",
      kSecAttrSynchronizable as String: false,
      kSecUseDataProtectionKeychain as String: protected,
    ]
    if let keychain { query[kSecMatchSearchList as String] = [keychain] }
    if let key { query[kSecAttrAccount as String] = key }
    return query
  }

  func read(_ key: String, protected: Bool = false) throws -> String? {
    var query = query(key, protected: protected)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    guard status == errSecSuccess else { throw SecretStorageErrorGlitch(status: status) }
    guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
      throw SecretStorageErrorGlitch(status: errSecDecode)
    }
    return value
  }

  func write(_ key: String, value: String) throws {
    var query = query(key)
    let data = Data(value.utf8)
    var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if status == errSecItemNotFound {
      query.removeValue(forKey: kSecMatchSearchList as String)
      if let keychain { query[kSecUseKeychain as String] = keychain }
      query[kSecValueData as String] = data
      query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
      status = SecItemAdd(query as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw SecretStorageErrorGlitch(status: status) }
  }

  func nodeKeys() throws -> [String] {
    var query = query()
    query[kSecReturnAttributes as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitAll
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return [] }
    guard status == errSecSuccess else { throw SecretStorageErrorGlitch(status: status) }
    guard let items = result as? [[String: Any]] else {
      throw SecretStorageErrorGlitch(status: errSecDecode)
    }
    return items.compactMap { $0[kSecAttrAccount as String] as? String }
      .filter { $0.hasPrefix("glitch_exit_node_") }
  }
}
