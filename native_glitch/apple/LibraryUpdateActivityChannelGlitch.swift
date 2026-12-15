import ActivityKit
import Flutter
import UIKit

final class LibraryUpdateActivityChannelGlitch {
  static let shared = LibraryUpdateActivityChannelGlitch()

  func attach(_ messenger: FlutterBinaryMessenger) {
    if #available(iOS 16.2, *) { Task { @MainActor in await self.end() } }
    let channel = FlutterMethodChannel(name: "glitch/library_update_activity", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard #available(iOS 16.2, *), let self else {
        result(nil)
        return
      }
      switch call.method {
      case "update":
        let arguments = call.arguments as? [String: Any] ?? [:]
        let state = LibraryUpdateActivityAttributesGlitch.ContentState(
          done: arguments["done"] as? Int ?? 0, failed: arguments["failed"] as? Int ?? 0,
          total: arguments["total"] as? Int ?? 0)
        Task { @MainActor in
          await self.update(state)
          result(nil)
        }
      case "end":
        Task { @MainActor in
          await self.end()
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  @available(iOS 16.2, *)
  @MainActor private func update(_ state: LibraryUpdateActivityAttributesGlitch.ContentState) async {
    let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(10))
    let activities = Activity<LibraryUpdateActivityAttributesGlitch>.activities
    if let activity = activities.first {
      await activity.update(content)
      for duplicate in activities.dropFirst() {
        await duplicate.end(nil, dismissalPolicy: .immediate)
      }
      return
    }
    guard UIApplication.shared.applicationState == .active,
          ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      _ = try Activity.request(attributes: LibraryUpdateActivityAttributesGlitch(identifier: UUID().uuidString),
        content: content, pushType: nil)
    } catch {
      NSLog("[GlitchLibraryUpdate] Live Activity unavailable: %@", String(describing: error))
    }
  }

  @available(iOS 16.2, *)
  @MainActor private func end() async {
    for activity in Activity<LibraryUpdateActivityAttributesGlitch>.activities {
      await activity.end(nil, dismissalPolicy: .immediate)
    }
  }
}
