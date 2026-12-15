import ActivityKit

@available(iOS 16.2, *)
struct LibraryUpdateActivityAttributesGlitch: ActivityAttributes {
  struct ContentState: Codable, Hashable {
    var done: Int
    var failed: Int
    var total: Int

    var fraction: Double { total > 0 ? min(1, max(0, Double(done) / Double(total))) : 0 }
  }

  var identifier: String
}
