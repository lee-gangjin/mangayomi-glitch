import Foundation

@main
struct DownloadFileTestsGlitch {
  static func main() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }
    let url = "https://example.com/chapter"
    let response = HTTPURLResponse(url: URL(string: url)!, statusCode: 200,
      httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/html; charset=utf-8"])!
    func publish(_ bytes: [UInt8], _ path: String, _ kind: String?) throws {
      let temp = root.appendingPathComponent(UUID().uuidString)
      try Data(bytes).write(to: temp)
      try BackgroundDownloadFileGlitch.publish(temp, path: path, url: url, kind: kind, response: response)
    }
    let video = root.appendingPathComponent("video.mp4").path
    do {
      try publish(Array("<html>error</html>".utf8), video, "video")
      preconditionFailure("An HTTP 200 error page cannot become a video")
    } catch { precondition(!fm.fileExists(atPath: video)) }
    try publish([0, 0, 0, 24] + Array("ftypisom".utf8), video, "video")
    precondition(BackgroundDownloadFileGlitch.completedFileExists(path: video, url: url, kind: "video"))
    try Data([1]).write(to: URL(fileURLWithPath: video))
    precondition(!BackgroundDownloadFileGlitch.completedFileExists(path: video, url: url, kind: "video"))
    let image = root.appendingPathComponent("0001").path
    try Data().write(to: URL(fileURLWithPath: image + ".png"))
    precondition(!BackgroundDownloadFileGlitch.completedFileExists(path: image, url: url, kind: "image"))
    let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=")!
    try png.prefix(24).write(to: URL(fileURLWithPath: image + ".png"))
    precondition(!BackgroundDownloadFileGlitch.completedFileExists(path: image, url: url, kind: "image"))
    try Data([0xff, 0xd8, 0xff, 0x00]).write(to: URL(fileURLWithPath: image + ".jpg"))
    try publish(Array(png), image, nil)
    precondition(!fm.fileExists(atPath: image + ".jpg"))
    let repaired = try Data(contentsOf: URL(fileURLWithPath: image + ".png"))
    precondition(repaired == png)
    try publish(Array(png) + [99], image, "image")
    let preserved = try Data(contentsOf: URL(fileURLWithPath: image + ".png"))
    precondition(preserved == repaired)
    try Data("<html>error</html>".utf8).write(to: URL(fileURLWithPath: image + ".jpg"))
    precondition(BackgroundDownloadFileGlitch.publishedImage(image)?.path == image + ".png")
    precondition(BackgroundDownloadFileGlitch.completedFileExists(path: image, url: url, kind: nil))
    precondition(!BackgroundDownloadFileGlitch.completedFileExists(path: image, url: url + "/changed", kind: "image"))
    try publish([0xff, 0xd8, 0xff, 0], image, "image")
    precondition(BackgroundDownloadFileGlitch.publishedImage(image)?.path == image + ".png")
    try Data().write(to: URL(fileURLWithPath: image + ".png"))
    precondition(!BackgroundDownloadFileGlitch.completedFileExists(path: image, url: url, kind: "image"))
    try publish(Array(png), image, "image")
    precondition(BackgroundDownloadFileGlitch.completedFileExists(path: image, url: url, kind: "image"))
    for (paths, skipped) in [([image, image + "-missing"], 0), ([image], 3), ([image, image], 0)] {
      do {
        _ = try BackgroundDownloadFileGlitch.archivePages(paths, skipped: skipped)
        preconditionFailure("A missing, skipped or repeated page cannot be archived")
      } catch {}
      precondition(fm.fileExists(atPath: image + ".png"))
    }
    let segment = root.appendingPathComponent("TS_1.ts.raw").path
    do {
      try publish(Array("  <!DOCTYPE html><html>blocked</html>".utf8), segment, "file")
      preconditionFailure("A web page cannot become a segment")
    } catch { precondition(!fm.fileExists(atPath: segment)) }
    try publish([0x47, 0x40, 0x11, 0x10] + Array(repeating: 0, count: 60), segment, "file")
    precondition(BackgroundDownloadFileGlitch.completedFileExists(path: segment, url: url, kind: "file"))
    precondition(!BackgroundDownloadFileGlitch.validKind("unknown"))
    precondition(!BackgroundDownloadFileGlitch.validKind("document"))
    print("PASS: native image/video validation, receipts and recovery")
  }
}
