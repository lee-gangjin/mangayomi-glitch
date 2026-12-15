import Foundation
#if canImport(FoundationModels)
import FoundationModels

enum AppleIntelligenceFailureGlitch: Error {
  case failure(String)
}

struct AppleIntelligenceDiagnosticGlitch: Error {
  let code: String
  let mode: String
  let stage: String
  let counts: [String: Int]

  var details: [String: Any] {
    let os = ProcessInfo.processInfo.operatingSystemVersion
    var value: [String: Any] = ["mode": mode, "stage": stage,
      "os": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"]
    for (key, count) in counts { value[key] = count }
    return value
  }
}

@available(iOS 26.0, macOS 26.0, *)
enum AppleIntelligenceGlitch {
  static func availability(languages: [String]) -> String {
    let model = SystemLanguageModel.default
    switch model.availability {
    case .available:
      return languages.allSatisfy { model.supportsLocale(Locale(identifier: $0)) }
        ? "available" : "unsupported_language"
    case .unavailable(let reason):
      switch reason {
      case .deviceNotEligible: return "device_not_eligible"
      case .appleIntelligenceNotEnabled: return "not_enabled"
      case .modelNotReady: return "model_not_ready"
      @unknown default: return "unavailable"
      }
    @unknown default: return "unavailable"
    }
  }

  static func generate(instructions: String, input: String, languages: [String]) async throws -> String {
    let responseTokenReserve = 1024
    var stage = "availability"
    var counts: [String: Int] = [:]
    do {
      try Task.checkCancellation()
      let status = availability(languages: languages)
      guard status == "available" else { throw AppleIntelligenceFailureGlitch.failure(status) }
      let model = SystemLanguageModel.default
      stage = "preflight"
      counts["contextTokens"] = model.contextSize
      counts["reservedTokens"] = responseTokenReserve
      guard responseTokenReserve < model.contextSize else {
        throw AppleIntelligenceFailureGlitch.failure("context_budget")
      }
      let session = LanguageModelSession(model: model, instructions: instructions)
      if #available(iOS 26.4, macOS 26.4, *) {
        let instructionsTokens = try await model.tokenCount(for: Instructions(instructions))
        counts["instructionsTokens"] = instructionsTokens
        let inputTokens = try await model.tokenCount(for: Prompt(input))
        counts["inputTokens"] = inputTokens
        guard instructionsTokens + inputTokens + responseTokenReserve + 64 <= model.contextSize else {
          throw AppleIntelligenceFailureGlitch.failure("context_budget")
        }
      }
      let options = GenerationOptions(samplingMode: .greedy)
      stage = "generate"
      let output = try await session.respond(to: input, options: options).content
      try Task.checkCancellation()
      return output
    } catch {
      throw AppleIntelligenceDiagnosticGlitch(code: errorCode(error),
        mode: "plain", stage: stage, counts: counts)
    }
  }

  static func errorCode(_ error: Error) -> String {
    if let diagnostic = error as? AppleIntelligenceDiagnosticGlitch { return diagnostic.code }
    if error is CancellationError { return "cancelled" }
    if case AppleIntelligenceFailureGlitch.failure(let code) = error { return code }
    if #available(iOS 27.0, macOS 27.0, *) {
      if let failure = error as? LanguageModelError {
        switch failure {
        case .contextSizeExceeded: return "context_budget"
        case .guardrailViolation: return "guardrail"
        case .refusal: return "refusal"
        case .unsupportedLanguageOrLocale: return "unsupported_language"
        case .rateLimited: return "busy"
        case .timeout: return "timeout"
        default: return "generation_failed"
        }
      }
      if error is SystemLanguageModel.Error { return "model_not_ready" }
      if error is LanguageModelSession.Error { return "busy" }
      return "generation_failed"
    } else {
      return legacyErrorCode(error)
    }
  }

  @available(iOS, introduced: 26.0, deprecated: 27.0)
  @available(macOS, introduced: 26.0, deprecated: 27.0)
  private static func legacyErrorCode(_ error: Error) -> String {
    if let failure = error as? LanguageModelSession.GenerationError {
      switch failure {
      case .exceededContextWindowSize: return "context_budget"
      case .assetsUnavailable: return "model_not_ready"
      case .guardrailViolation: return "guardrail"
      case .refusal: return "refusal"
      case .unsupportedLanguageOrLocale: return "unsupported_language"
      case .rateLimited, .concurrentRequests: return "busy"
      case .decodingFailure: return "invalid_output"
      default: return "generation_failed"
      }
    }
    return "generation_failed"
  }
}
#endif
