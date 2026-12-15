import Foundation
import Security

let leaf = "ca2f40aaf6c1da068a753f8ebedbbe7ff2734830"

func parentIsApp() -> Bool {
  var code: SecCode?
  var requirement: SecRequirement?
  let text = "identifier \"me.espr.mangayomi\" and certificate leaf = H\"\(leaf)\""
  guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributePid: getppid()] as CFDictionary, [], &code) == errSecSuccess,
        SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
        let code else { return false }
  return SecCodeCheckValidity(code, [], requirement) == errSecSuccess
}

func finish(_ output: String, _ status: Int32) -> Never {
  FileHandle.standardOutput.write(Data(output.utf8))
  exit(status)
}

let arguments = CommandLine.arguments
let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
guard parentIsApp() else { finish(String(errSecAuthFailed), 1) }
let store = KeychainSecretStoreGlitch()
do {
  switch (arguments.count, arguments.dropFirst().first) {
  case (4, "read"):
    guard let value = try store.read(arguments[2], protected: arguments[3] == "1") else { finish("", 2) }
    finish(value, 0)
  case (3, "write"):
    try store.write(arguments[2], value: input)
    finish("", 0)
  case (2, "check"):
    finish("", 0)
  case (2, "list"):
    finish(try store.nodeKeys().joined(separator: "\n"), 0)
  default:
    finish(String(errSecParam), 1)
  }
} catch {
  finish(String((error as? SecretStorageErrorGlitch)?.status ?? errSecInternalError), 1)
}
