import ImageIO

extension PageOcrChannelGlitch {
  func checkRetry(_ root: URL) throws {
    func attempt() -> Bool {
      do {
        _ = try load(root.path, "auto", "auto")
        return false
      } catch {
        return String(describing: error).contains("det device cpuOnly:")
      }
    }
    precondition(!attempt())
    try FileManager.default.createDirectory(at: root.appendingPathComponent("det-device.mlmodelc"), withIntermediateDirectories: true)
    precondition(attempt())
  }

  func checkPages(_ root: URL) throws {
    let first = root.appendingPathComponent("a.png")
    let second = root.appendingPathComponent("b.png")
    try autoreleasepool {
      let bitmap = UpscaleBitmapGlitch.context(width: 1440, height: 32768)!
      bitmap.fill(CGRect(x: 0, y: 0, width: 1440, height: 32768))
      let writer = CGImageDestinationCreateWithURL(first as CFURL, "public.png" as CFString, 1, nil)!
      CGImageDestinationAddImage(writer, bitmap.makeImage()!, nil)
      precondition(CGImageDestinationFinalize(writer))
      try FileManager.default.copyItem(at: first, to: second)
    }
    for url in [first, second] {
      try autoreleasepool {
        let decoded = try image(url.path)
        let cached = try image(url.path)
        precondition(decoded === cached)
      }
    }
    let small = UpscaleBitmapGlitch.context(width: 24, height: 8)!
    let writer = CGImageDestinationCreateWithURL(second as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, small.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(writer))
    let replaced = try image(second.path, fresh: true)
    precondition(replaced.width == 24)
    _ = try? image(root.appendingPathComponent("missing").path)
    precondition(page == nil)
  }
}

let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
try PageOcrChannelGlitch.shared.checkPages(root)
try PageOcrChannelGlitch.shared.checkRetry(root)
