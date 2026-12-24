import ActivityKit
import BackgroundTasks
import Foundation

@available(iOS 16.2, *)
struct DownloadActivityAttributesGlitch: ActivityAttributes {
  struct ContentState: Codable, Hashable {}
  var identifier: String
}

final class LegacyDownloadsGlitch: NSObject, URLSessionDelegate {
  private static let retired = "glitchRetiredIOSDownloads"

  static func retire() {
    if #available(iOS 16.2, *) {
      Task {
        for activity in Activity<DownloadActivityAttributesGlitch>.activities {
          await activity.end(nil, dismissalPolicy: .immediate)
        }
      }
    }
    guard let bundle = Bundle.main.bundleIdentifier else { return }
    if #available(iOS 26.0, *) {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: bundle + ".translations.continued")
    }
    guard !UserDefaults.standard.bool(forKey: retired) else { return }
    if #available(iOS 26.0, *) {
      BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: bundle + ".downloads.continued")
    }
    let config = URLSessionConfiguration.background(withIdentifier: bundle + ".images")
    config.sessionSendsLaunchEvents = false
    URLSession(configuration: config, delegate: LegacyDownloadsGlitch(), delegateQueue: nil)
      .invalidateAndCancel()
  }

  func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
    guard error == nil,
          let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
    else { return }
    do {
      for name in ["glitch-ios-downloads.json", "glitch-ios-downloads.json.migrated",
                   "glitch-ios-downloads-session.json", "glitch-download-records"] {
        let url = root.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path) {
          try FileManager.default.removeItem(at: url)
        }
      }
      UserDefaults.standard.set(true, forKey: Self.retired)
    } catch {
      NSLog("[Glitch] Legacy download cleanup failed: %@", error.localizedDescription)
    }
  }
}
