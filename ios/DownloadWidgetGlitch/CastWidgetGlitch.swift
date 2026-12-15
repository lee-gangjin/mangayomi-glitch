import ActivityKit
import SwiftUI
import WidgetKit

@main
struct GlitchWidgetBundle: WidgetBundle {
  var body: some Widget {
    DownloadWidgetGlitch()
    CastWidgetGlitch()
    LibraryUpdateWidgetGlitch()
  }
}

struct CastWidgetGlitch: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: CastActivityAttributesGlitch.self) { context in
      CastActivityContentGlitch(state: context.state, stale: context.isStale)
        .activityBackgroundTint(nil)
    } dynamicIsland: { context in
      DynamicIsland {
        DynamicIslandExpandedRegion(.center) {
          CastActivityContentGlitch(state: context.state, stale: context.isStale, island: true)
        }
      } compactLeading: {
        Image(systemName: "tv").font(.system(size: 13, weight: .semibold))
      } compactTrailing: {
        Text(context.state.started, style: .timer)
          .font(.caption2).monospacedDigit().frame(width: 44)
      } minimal: {
        Image(systemName: "tv").font(.system(size: 13, weight: .semibold))
      }
    }
  }
}

struct CastActivityContentGlitch: View {
  let state: CastActivityAttributesGlitch.ContentState
  let stale: Bool
  var island = false

  private var ko: Bool { Locale.preferredLanguages.first?.hasPrefix("ko") == true }

  private var status: String {
    let phase = stale ? (ko ? "마지막 확인 상태" : "Last known state") : (ko ? "전송 중" : "Casting")
    return state.route.isEmpty ? phase : "\(state.route) · \(phase)"
  }

  var body: some View {
    HStack(alignment: .top, spacing: 12) {
      Image(systemName: "tv")
        .font(.system(size: 18, weight: .semibold))
        .frame(width: 36, height: 36)
        .background(Color.accentColor.opacity(0.16), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
      VStack(alignment: .leading, spacing: 2) {
        Text(state.title.isEmpty ? "Mangayomi Glitch" : state.title)
          .font(.headline).lineLimit(2).minimumScaleFactor(0.85)
        Text(status).font(.subheadline).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Spacer(minLength: 8)
      VStack(alignment: .trailing, spacing: 2) {
        Text(state.started, style: .time).font(.caption).foregroundStyle(.secondary)
        Text(state.started, style: .timer).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
          .frame(width: 56, alignment: .trailing)
      }
    }
    .padding(.horizontal, island ? 8 : 20)
    .padding(.vertical, island ? 4 : 14)
    .dynamicTypeSize(...DynamicTypeSize.large)
  }
}
