import FlutterMacOS
import Foundation

final class SecretStorageChannelGlitch {
  static let shared = SecretStorageChannelGlitch()
  private lazy var bundle = SecretBundleGlitch()
  private let queue = DispatchQueue(label: "glitch.secure_storage")

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "glitch/secure_storage", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      guard let args = call.arguments as? [String: Any], let key = args["key"] as? String,
            SecretBundleGlitch.keys.contains(key) || key == "glitch_e2ee_fresh_v1" ||
            key == "glitch_ai_api_key_gemini" ||
            key == "glitch_assistant_pair" || key.hasPrefix("glitch_exit_node_") else {
        result(FlutterError(code: "secure_storage", message: "Invalid secret key", details: nil)); return
      }
      guard call.method == "read" || call.method == "write" else {
        result(FlutterMethodNotImplemented); return
      }
      if call.method == "write", !(args["value"] is String || args["value"] is NSNull) {
        result(FlutterError(code: "secure_storage", message: "Invalid secret value", details: nil)); return
      }
      queue.async { [self] in
        do {
          var value: String?
          if call.method == "read" { value = try bundle.read(key) }
          else { try bundle.write(key, value: args["value"] as? String) }
          let reply = value
          DispatchQueue.main.async { result(reply) }
        } catch {
          let status = (error as? SecretStorageErrorGlitch)?.status
          DispatchQueue.main.async {
            result(FlutterError(code: "secure_storage", message: "Keychain access failed", details: status))
          }
        }
      }
    }
  }
}
