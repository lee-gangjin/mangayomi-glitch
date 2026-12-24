import Foundation
import Vision
#if os(iOS)
import Flutter
import UIKit
#else
import FlutterMacOS
import AppKit
#endif
#if canImport(Translation)
import SwiftUI
import Translation
#endif

final class PageTranslateChannelGlitch {
  static let shared = PageTranslateChannelGlitch()
  private let queue = DispatchQueue(label: "glitch.page_translate", qos: .userInitiated)

  func attach(_ messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "glitch/page_translate", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "supported":
        #if canImport(Translation)
        if #available(iOS 18.0, macOS 15.0, *) { result(true) } else { result(false) }
        #else
        result(false)
        #endif
      case "installed":
        #if canImport(Translation)
        if #available(iOS 18.0, macOS 15.0, *),
           let source = args["source"] as? String, let target = args["target"] as? String {
          Task { @MainActor in
            let status = await LanguageAvailability().status(
              from: TranslationHostGlitch.language(source), to: TranslationHostGlitch.language(target))
            result(status == .installed)
          }
          return
        }
        #endif
        result(false)
      case "recognize":
        guard let source = args["source"] as? String else { return result(FlutterError(code: "args", message: nil, details: nil)) }
        let lang = args["lang"] as? String ?? "ja"
        queue.async {
          do {
            let lines = try self.recognize(path: source, lang: lang)
            DispatchQueue.main.async { result(lines) }
          } catch {
            DispatchQueue.main.async { result(FlutterError(code: "recognize", message: error.localizedDescription, details: nil)) }
          }
        }
      case "translate":
        guard let texts = args["texts"] as? [String], let target = args["target"] as? String else {
          return result(FlutterError(code: "args", message: nil, details: nil))
        }
        #if canImport(Translation)
        if #available(iOS 18.0, macOS 15.0, *) {
          TranslationHostGlitch.shared.translate(texts: texts, source: args["source"] as? String, target: target) { translated, error in
            if let translated { result(translated) } else {
              let code: String
              switch error {
              case is CancellationError: code = "cancelled"
              case let error? where TranslationError.unsupportedLanguagePairing ~= error: code = "unsupported_language"
              default: code = "translate"
              }
              result(FlutterError(code: code, message: error?.localizedDescription, details: nil))
            }
          }
          return
        }
        #endif
        result(FlutterError(code: "unsupported", message: nil, details: nil))
      default: result(FlutterMethodNotImplemented)
      }
    }
  }

  private func recognize(path: String, lang: String) throws -> [[String: Any]] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    let preferred: [String] = {
      switch lang.prefix(2) {
      case "ja": return ["ja-JP"]
      case "ko": return ["ko-KR"]
      case "zh": return ["zh-Hans", "zh-Hant"]
      default: return ["en-US"]
      }
    }()
    request.recognitionLanguages = preferred + ["ja-JP", "ko-KR", "zh-Hans", "zh-Hant", "en-US"].filter { !preferred.contains($0) }
    if #available(iOS 16.0, macOS 13.0, *) { request.automaticallyDetectsLanguage = true }
    try VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:]).perform([request])
    return (request.results ?? []).compactMap { observation in
      guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else { return nil }
      let box = observation.boundingBox
      return ["x": box.minX, "y": 1 - box.maxY, "w": box.width, "h": box.height, "text": text]
    }
  }
}

#if canImport(Translation)
@available(iOS 18.0, macOS 15.0, *)
final class TranslationHostGlitch: ObservableObject {
  static let shared = TranslationHostGlitch()
  @Published var configuration: TranslationSession.Configuration?
  private var pending: [(source: Locale.Language?, target: Locale.Language, texts: [String], done: ([String]?, Error?) -> Void)] = []
  private var installed = false
  private var running = false

  static func language(_ code: String) -> Locale.Language {
    Locale.Language(identifier: code == "zh" ? "zh-Hans" : code)
  }

  func translate(texts: [String], source: String?, target: String, done: @escaping ([String]?, Error?) -> Void) {
    DispatchQueue.main.async { [self] in
      install()
      guard installed else { return done(nil, CocoaError(.featureUnsupported)) }
      let targetLanguage = Self.language(target)
      let sourceLanguage = source.map(Self.language)
      pending.append((sourceLanguage, targetLanguage, texts, done))
      if pending.count == 1 { startNext() }
    }
  }

  private func startNext() {
    guard let job = pending.first else { return }
    if configuration?.target == job.target && configuration?.source == job.source {
      configuration?.invalidate()
    } else {
      configuration = .init(source: job.source, target: job.target)
    }
  }

  @MainActor
  func run(_ session: TranslationSession) async {
    guard !running else { return }
    running = true
    defer { running = false }
    while let job = pending.first {
      guard job.source == session.sourceLanguage && job.target == session.targetLanguage else {
        startNext()
        return
      }
      defer { pending.removeFirst() }
      do {
        if let source = job.source,
           await LanguageAvailability().status(from: source, to: job.target) == .unsupported {
          throw TranslationError.unsupportedLanguagePairing
        }
        let requests = job.texts.map { TranslationSession.Request(sourceText: $0) }
        let responses = try await session.translations(from: requests)
        job.done(responses.map(\.targetText), nil)
      } catch {
        job.done(nil, error)
      }
    }
  }

  private func install() {
    guard !installed else { return }
    #if os(iOS)
    guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
          let root = window.rootViewController else { return }
    let host = UIHostingController(rootView: TranslationHostViewGlitch())
    host.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    host.view.backgroundColor = .clear
    host.view.isUserInteractionEnabled = false
    root.addChild(host)
    root.view.addSubview(host.view)
    host.didMove(toParent: root)
    #else
    guard let content = NSApp.keyWindow?.contentView ?? NSApp.windows.first?.contentView else { return }
    let host = NSHostingView(rootView: TranslationHostViewGlitch())
    host.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    content.addSubview(host)
    #endif
    installed = true
  }
}

@available(iOS 18.0, macOS 15.0, *)
struct TranslationHostViewGlitch: View {
  @ObservedObject var host = TranslationHostGlitch.shared
  var body: some View {
    Color.clear.frame(width: 1, height: 1)
      .translationTask(host.configuration) { session in await host.run(session) }
  }
}
#endif
