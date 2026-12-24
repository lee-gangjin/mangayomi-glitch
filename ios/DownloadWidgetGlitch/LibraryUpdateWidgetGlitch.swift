import ActivityKit
import SwiftUI
import WidgetKit

private let libraryUpdateTintGlitch = Color(red: 0.33, green: 0.56, blue: 1.0)
private let libraryUpdateSymbolGlitch = "arrow.triangle.2.circlepath"

struct LibraryUpdateWidgetGlitch: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: LibraryUpdateActivityAttributesGlitch.self) { context in
      LibraryUpdateActivityContentGlitch(state: context.state, stale: context.isStale)
        .activityBackgroundTint(nil)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.bottom) {
          LibraryUpdateActivityContentGlitch(state: context.state, stale: context.isStale, island: true)
        }
      } compactLeading: {
        Image(systemName: libraryUpdateSymbolGlitch)
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(libraryUpdateTintGlitch)
      } compactTrailing: {
        Text("\(context.state.done)/\(context.state.total)").font(.caption2).monospacedDigit()
          .contentTransition(.numericText())
      } minimal: {
        Image(systemName: libraryUpdateSymbolGlitch)
          .font(.system(size: 13, weight: .semibold)).foregroundStyle(libraryUpdateTintGlitch)
      }
      .keylineTint(libraryUpdateTintGlitch)
    }
  }
}

struct LibraryUpdateActivityContentGlitch: View {
  let state: LibraryUpdateActivityAttributesGlitch.ContentState
  let stale: Bool
  var island = false

  private var ko: Bool { Locale.preferredLanguages.first?.hasPrefix("ko") == true }

  private var status: String {
    if stale { return ko ? "일시 정지 · 앱을 열어 계속" : "Paused · Open the app to continue" }
    return state.failed > 0 ? (ko ? "실패 \(state.failed)" : "Failed: \(state.failed)") : ""
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 12) {
        Image(systemName: libraryUpdateSymbolGlitch)
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(libraryUpdateTintGlitch)
          .frame(width: 36, height: 36)
          .background(libraryUpdateTintGlitch.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        VStack(alignment: .leading, spacing: 2) {
          Text(ko ? "보관함 업데이트 중" : "Updating library")
            .font(.headline).lineLimit(1).minimumScaleFactor(0.85)
          if !status.isEmpty {
            Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Spacer(minLength: 8)
        Text("\(state.done) / \(state.total)")
          .font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
          .contentTransition(.numericText())
      }
      LibraryUpdateBarGlitch(fraction: state.fraction, tint: libraryUpdateTintGlitch)
    }
    .padding(.horizontal, island ? 16 : 20)
    .padding(.top, island ? 4 : 12)
    .padding(.bottom, island ? 12 : 14)
    .dynamicTypeSize(...DynamicTypeSize.large)
  }
}

private struct LibraryUpdateBarGlitch: View {
  let fraction: Double
  let tint: Color
  var body: some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule().fill(tint.opacity(0.18))
        Capsule().fill(tint)
          .frame(width: max(6, geometry.size.width * min(1, max(0, fraction))))
      }
    }
    .frame(height: 6)
  }
}
