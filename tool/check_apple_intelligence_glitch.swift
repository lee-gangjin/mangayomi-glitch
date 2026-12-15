import Foundation
import FoundationModels

@main
struct CheckAppleIntelligenceGlitch {
  static func main() async throws {
    guard #available(macOS 26.0, *) else { print("SKIP: OS"); return }
    precondition(AppleIntelligenceGlitch.errorCode(CancellationError()) == "cancelled")
    print("PASS: cancellation fixture")
    guard CommandLine.arguments.contains("--generate") else { return }
    let status = AppleIntelligenceGlitch.availability(languages: ["ja", "ko"])
    print("availability: \(status)")
    guard status == "available" else { print("SKIP: real model"); return }
    let plain = try await AppleIntelligenceGlitch.generate(
      instructions: "Translate Japanese to Korean. Return only the translation.",
      input: "猫は窓のそばにいます。", languages: ["ja", "ko"])
    precondition(!plain.isEmpty)
    print("synthetic plain: \(plain)")
    do {
      _ = try await AppleIntelligenceGlitch.generate(
        instructions: "Translate.", input: String(repeating: "猫", count: 10000),
        languages: ["ja", "ko"])
      preconditionFailure("context overflow accepted")
    } catch {
      precondition(AppleIntelligenceGlitch.errorCode(error) == "context_budget")
      let diagnostic = error as! AppleIntelligenceDiagnosticGlitch
      precondition(diagnostic.mode == "plain")
      if #available(macOS 26.4, *) {
        precondition(diagnostic.stage == "preflight" && diagnostic.counts["inputTokens"]! > 0)
      }
      precondition(diagnostic.details["input"] == nil && diagnostic.details["instructions"] == nil)
    }
    do {
      _ = try await AppleIntelligenceGlitch.generate(instructions: "Translate", input: "test",
        languages: ["zz-XX"])
      preconditionFailure("unsupported language accepted")
    } catch {
      precondition(AppleIntelligenceGlitch.errorCode(error) == "unsupported_language")
      let diagnostic = error as! AppleIntelligenceDiagnosticGlitch
      precondition(diagnostic.stage == "availability" && diagnostic.counts.isEmpty)
    }
    let cancelled = Task {
      try await AppleIntelligenceGlitch.generate(
        instructions: "Write a long fictional story about a cat.", input: "Begin.",
        languages: ["en"])
    }
    try await Task.sleep(for: .milliseconds(100))
    cancelled.cancel()
    do {
      _ = try await cancelled.value
      preconditionFailure("cancelled generation completed")
    } catch { precondition(AppleIntelligenceGlitch.errorCode(error) == "cancelled") }
    let recovered = try await AppleIntelligenceGlitch.generate(
      instructions: "Reply with one word.", input: "Say hello.",
      languages: ["en"])
    precondition(!recovered.isEmpty)
    print("PASS: real model, context budget, unsupported language, cancellation and recovery")
  }
}
