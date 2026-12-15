import Foundation
#if os(iOS)
import Flutter
#else
import FlutterMacOS
#endif

@MainActor
final class AppleIntelligenceChannelGlitch {
  static let shared = AppleIntelligenceChannelGlitch()
  private var tasks: [String: Task<Void, Never>] = [:]
  private var tail: Task<Void, Never>?
  private var tailID: String?

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "glitch/apple_intelligence", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      if call.method == "cancel" {
        if let id = args["id"] as? String { tasks[id]?.cancel() }
        result(nil)
        return
      }
      guard call.method == "availability" || call.method == "generate" else {
        result(FlutterMethodNotImplemented)
        return
      }
      #if canImport(FoundationModels)
      if #available(iOS 26.0, macOS 26.0, *) {
        let languages = args["languages"] as? [String] ?? []
        if call.method == "availability" {
          result(AppleIntelligenceGlitch.availability(languages: languages))
          return
        }
        guard let id = args["id"] as? String, tasks[id] == nil,
              let instructions = args["instructions"] as? String,
              let input = args["input"] as? String,
              instructions.utf8.count <= 65536, input.utf8.count <= 131072 else {
          result(FlutterError(code: "invalid_request", message: nil, details: nil))
          return
        }
        let preceding = tail
        let task = Task { @MainActor in
          defer {
            tasks.removeValue(forKey: id)
            if tailID == id { tail = nil; tailID = nil }
          }
          await preceding?.value
          do {
            try Task.checkCancellation()
            let output = try await AppleIntelligenceGlitch.generate(
              instructions: instructions, input: input, languages: languages)
            result(output)
          } catch {
            result(FlutterError(code: AppleIntelligenceGlitch.errorCode(error), message: nil,
              details: (error as? AppleIntelligenceDiagnosticGlitch)?.details))
          }
        }
        tasks[id] = task
        tail = task
        tailID = id
        return
      }
      #endif
      if call.method == "availability" { result("unsupported") }
      else { result(FlutterError(code: "unsupported", message: nil, details: nil)) }
    }
  }
}
