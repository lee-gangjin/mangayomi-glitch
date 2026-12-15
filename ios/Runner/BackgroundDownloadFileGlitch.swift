import Foundation
import ImageIO

enum BackgroundDownloadFileGlitch {
  static func validKind(_ kind: String?) -> Bool {
    kind == nil || ["image", "file", "video"].contains(kind!)
  }

  static func publish(_ location: URL, path: String, url: String, kind: String?, response: HTTPURLResponse) throws {
    try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: location.path)
    let handle = try FileHandle(forReadingFrom: location)
    let bytes = [UInt8](handle.readData(ofLength: 32))
    try handle.close()
    let ext: String
    if kind == nil || kind == "image" {
      guard let detected = imageExtension(bytes) else {
        throw NSError(domain: "GlitchDownload", code: 2, userInfo: [NSLocalizedDescriptionKey: "Response is not a supported image"])
      }
      ext = detected
    } else {
      guard !bytes.isEmpty else {
        throw NSError(domain: "GlitchDownload", code: 2, userInfo: [NSLocalizedDescriptionKey: "Empty download"])
      }
      guard kind != "file" || !markup(bytes) else {
        throw NSError(domain: "GlitchDownload", code: 2, userInfo: [NSLocalizedDescriptionKey: "Response is a web page"])
      }
      if kind == "video" {
        let mp4 = bytes.count >= 12 && String(bytes: bytes[4..<8], encoding: .ascii) == "ftyp"
        let webm = bytes.starts(with: [0x1a, 0x45, 0xdf, 0xa3])
        guard mp4 || webm || bytes.first == 0x47 else {
          throw NSError(domain: "GlitchDownload", code: 2, userInfo: [NSLocalizedDescriptionKey: "Response is not a supported video"])
        }
      }
      ext = ""
    }
    if (kind == nil || kind == "image"), publishedImage(path, url: url) != nil { return }
    let target = URL(fileURLWithPath: path + ext)
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    if !completedFileExists(path: path, url: url, kind: kind),
       FileManager.default.fileExists(atPath: target.path) {
      try FileManager.default.removeItem(at: target)
    }
    if !FileManager.default.fileExists(atPath: target.path) {
      try FileManager.default.moveItem(at: location, to: target)
    }
    do {
      let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
      let receipt: [String: Any] = ["url": url, "size": attributes[.size] as? NSNumber ?? 0, "extension": ext]
      try JSONSerialization.data(withJSONObject: receipt).write(to: URL(fileURLWithPath: path + ".complete-glitch"), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      if kind == nil || kind == "image" {
        for stale in [".jpg", ".png", ".gif", ".webp", ".avif"] where stale != ext {
          try? FileManager.default.removeItem(atPath: path + stale)
        }
      }
    }
  }

  static func markup(_ bytes: [UInt8]) -> Bool {
    let text = String(decoding: bytes.drop { $0 == 0xef || $0 == 0xbb || $0 == 0xbf || $0 == 0x20 || $0 == 0x09 || $0 == 0x0a || $0 == 0x0d }, as: UTF8.self).lowercased()
    return text.hasPrefix("<!doctype") || text.hasPrefix("<html") || text.hasPrefix("<head") || text.hasPrefix("<body")
  }

  static func completedFileExists(path: String, url: String, kind: String?) -> Bool {
    if kind == nil || kind == "image" {
      return publishedImage(path, url: url) != nil
    }
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: path),
          let size = attrs[.size] as? NSNumber, size.int64Value > 0,
          let data = try? Data(contentsOf: URL(fileURLWithPath: path + ".complete-glitch")),
          let receipt = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          receipt["url"] as? String == url,
          (receipt["size"] as? NSNumber)?.int64Value == size.int64Value else { return false }
    return true
  }

  static func archivePages(_ paths: [String], skipped: Int) throws -> [URL] {
    let files = paths.compactMap { publishedImage($0) }
    guard files.count == paths.count else {
      throw NSError(domain: "GlitchDownload", code: 4, userInfo: [NSLocalizedDescriptionKey: "Page file missing"])
    }
    guard skipped == 0, !files.isEmpty, Set(files.map { $0.lastPathComponent }).count == files.count else {
      throw NSError(domain: "GlitchDownload", code: 4, userInfo: [NSLocalizedDescriptionKey: "Page list incomplete"])
    }
    return files
  }

  static func publishedImage(_ path: String, url: String? = nil) -> URL? {
    let receiptURL = URL(fileURLWithPath: path + ".complete-glitch")
    let receiptData = try? Data(contentsOf: receiptURL)
    let receipt = receiptData.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
    for ext in [".jpg", ".png", ".gif", ".webp", ".avif"] {
      let file = URL(fileURLWithPath: path + ext)
      guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
      defer { try? handle.close() }
      guard let data = try? handle.read(upToCount: 32),
            imageExtension([UInt8](data)) == ext,
            let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
            let size = attrs[.size] as? NSNumber else { continue }
      if let receipt = receipt {
        if (receipt["size"] as? NSNumber) == size,
           receipt["extension"] as? String == ext,
           url == nil || receipt["url"] as? String == url { return file }
        continue
      }
      guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
            CGImageSourceCreateThumbnailAtIndex(source, 0, [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: 1,
              kCGImageSourceShouldCache: false
            ] as CFDictionary) != nil,
            CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { continue }
      if let url = url {
        let saved: [String: Any] = ["url": url, "size": size, "extension": ext]
        try? JSONSerialization.data(withJSONObject: saved).write(to: receiptURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      }
      return file
    }
    return nil
  }

  static func imageExtension(_ b: [UInt8]) -> String? {
    if b.starts(with: [0xff, 0xd8, 0xff]) { return ".jpg" }
    if b.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return ".png" }
    if b.count >= 12, String(bytes: b[0..<4], encoding: .ascii) == "RIFF",
       String(bytes: b[8..<12], encoding: .ascii) == "WEBP" { return ".webp" }
    if b.starts(with: Array("GIF87a".utf8)) || b.starts(with: Array("GIF89a".utf8)) { return ".gif" }
    if b.count >= 12, String(bytes: b[4..<8], encoding: .ascii) == "ftyp",
       ["avif", "avis"].contains(String(bytes: b[8..<12], encoding: .ascii) ?? "") { return ".avif" }
    return nil
  }

}
