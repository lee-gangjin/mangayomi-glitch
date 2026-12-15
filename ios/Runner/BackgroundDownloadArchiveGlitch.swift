import CommonCrypto
import Foundation
import zlib

enum BackgroundDownloadArchiveGlitch {
  struct Entry {
    var name: String
    var file: URL? = nil
    var data: Data? = nil
  }

  private static let chunk = 1 << 20
  private static let zip32 = UInt64(UInt32.max)

  static func write(_ entries: [Entry], to destination: URL) throws {
    guard !entries.isEmpty, entries.count < Int(UInt16.max) else { throw failure("Unsupported entry count") }
    let temporary = URL(fileURLWithPath: destination.path + ".glitch-part")
    try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else { throw failure("Cannot create archive") }
    var published = false
    defer { if !published { try? FileManager.default.removeItem(at: temporary) } }
    let handle = try FileHandle(forWritingTo: temporary)
    var closed = false
    defer { if !closed { try? handle.close() } }
    let stamp = dosStamp(Date())
    var central = Data()
    var offset: UInt64 = 0
    for entry in entries {
      let name = Data(entry.name.utf8)
      guard offset < zip32, name.count < Int(UInt16.max) else { throw failure("Archive exceeds ZIP32 limits") }
      var local = Data()
      local.append(le32(0x04034b50))
      local.append(le16(20)); local.append(le16(0x0800)); local.append(le16(0))
      local.append(le16(stamp.time)); local.append(le16(stamp.date))
      let fields = offset + UInt64(local.count)
      local.append(Data(count: 12))
      local.append(le16(UInt16(name.count))); local.append(le16(0))
      local.append(name)
      try handle.write(contentsOf: local)
      let (crc, size) = try copy(entry, to: handle)
      var measured = le32(crc)
      measured.append(le32(UInt32(size))); measured.append(le32(UInt32(size)))
      try handle.seek(toOffset: fields)
      try handle.write(contentsOf: measured)
      try handle.seek(toOffset: offset + UInt64(local.count) + size)
      central.append(le32(0x02014b50))
      central.append(le16(20)); central.append(le16(20)); central.append(le16(0x0800)); central.append(le16(0))
      central.append(le16(stamp.time)); central.append(le16(stamp.date))
      central.append(measured)
      central.append(le16(UInt16(name.count))); central.append(le16(0)); central.append(le16(0))
      central.append(le16(0)); central.append(le16(0)); central.append(le32(0))
      central.append(le32(UInt32(offset)))
      central.append(name)
      offset += UInt64(local.count) + size
    }
    guard offset < zip32, UInt64(central.count) < zip32 else { throw failure("Archive exceeds ZIP32 limits") }
    try handle.write(contentsOf: central)
    var end = Data()
    end.append(le32(0x06054b50))
    end.append(le16(0)); end.append(le16(0))
    end.append(le16(UInt16(entries.count))); end.append(le16(UInt16(entries.count)))
    end.append(le32(UInt32(central.count))); end.append(le32(UInt32(offset)))
    end.append(le16(0))
    try handle.write(contentsOf: end)
    try handle.synchronize()
    try handle.close()
    closed = true
    guard rename(temporary.path, destination.path) == 0 else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
    }
    published = true
    try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
      ofItemAtPath: destination.path)
  }

  private static func copy(_ entry: Entry, to handle: FileHandle) throws -> (UInt32, UInt64) {
    var crc = crc32(0, nil, 0)
    var size: UInt64 = 0
    try read(entry) { data in
      size += UInt64(data.count)
      guard size < zip32 else { throw failure("Archive exceeds ZIP32 limits") }
      try handle.write(contentsOf: data)
      data.withUnsafeBytes { bytes in
        crc = crc32(crc, bytes.baseAddress?.assumingMemoryBound(to: Bytef.self), uInt(bytes.count))
      }
    }
    return (UInt32(truncatingIfNeeded: crc), size)
  }

  private static func read(_ entry: Entry, _ consume: (Data) throws -> Void) throws {
    if let data = entry.data {
      try consume(data)
      return
    }
    guard let file = entry.file else { throw failure("Entry has no content") }
    let input = try FileHandle(forReadingFrom: file)
    defer { try? input.close() }
    while let data = try input.read(upToCount: chunk), !data.isEmpty {
      try consume(data)
    }
  }

  private static func dosStamp(_ date: Date) -> (time: UInt16, date: UInt16) {
    let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    let year = max(1980, min(2107, parts.year ?? 1980))
    let time = UInt16(((parts.hour ?? 0) << 11) | ((parts.minute ?? 0) << 5) | ((parts.second ?? 0) / 2))
    let day = UInt16(((year - 1980) << 9) | ((parts.month ?? 1) << 5) | (parts.day ?? 1))
    return (time, day)
  }

  private static func le16(_ value: UInt16) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
  private static func le32(_ value: UInt32) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
  private static func failure(_ message: String) -> NSError {
    NSError(domain: "GlitchDownload", code: 3, userInfo: [NSLocalizedDescriptionKey: message])
  }
}

enum BackgroundDownloadMergeGlitch {
  struct Segment: Codable {
    var name: String
    var key: String?
    var iv: String?
  }

  private static func failure(_ message: String) -> NSError {
    NSError(domain: "GlitchDownload", code: 5, userInfo: [NSLocalizedDescriptionKey: message])
  }

  static func write(_ segments: [Segment], directory: String, to output: String) throws {
    guard !segments.isEmpty else { throw failure("No segments to merge") }
    let staged = output + ".glitch-part"
    try FileManager.default.createDirectory(at: URL(fileURLWithPath: output).deletingLastPathComponent(),
      withIntermediateDirectories: true)
    try? FileManager.default.removeItem(atPath: staged)
    guard FileManager.default.createFile(atPath: staged, contents: nil,
      attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]),
      let handle = FileHandle(forWritingAtPath: staged) else { throw failure("Merge output unavailable") }
    do {
      for segment in segments {
        let source = URL(fileURLWithPath: directory).appendingPathComponent(segment.name)
        var data = try Data(contentsOf: source, options: .mappedIfSafe)
        guard !data.isEmpty else { throw failure("Segment missing") }
        if let key = segment.key.flatMap({ Data(base64Encoded: $0) }),
           let iv = segment.iv.flatMap({ Data(base64Encoded: $0) }) {
          data = try decrypt(data, key: key, iv: iv)
        } else if segment.key != nil {
          throw failure("Segment key unreadable")
        }
        try handle.write(contentsOf: data)
      }
      try handle.synchronize()
      try handle.close()
    } catch {
      try? handle.close()
      try? FileManager.default.removeItem(atPath: staged)
      throw error
    }
    if FileManager.default.fileExists(atPath: output) { try FileManager.default.removeItem(atPath: output) }
    try FileManager.default.moveItem(atPath: staged, toPath: output)
  }

  static func decrypt(_ data: Data, key: Data, iv: Data) throws -> Data {
    guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128 else { throw failure("Segment key invalid") }
    var output = Data(count: data.count + kCCBlockSizeAES128)
    var moved = 0
    let capacity = output.count
    let status = output.withUnsafeMutableBytes { target in
      data.withUnsafeBytes { source in
        key.withUnsafeBytes { keyBytes in
          iv.withUnsafeBytes { ivBytes in
            CCCrypt(CCOperation(kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
              keyBytes.baseAddress, key.count, ivBytes.baseAddress, source.baseAddress, data.count,
              target.baseAddress, capacity, &moved)
          }
        }
      }
    }
    guard status == kCCSuccess else { throw failure("Segment decryption failed") }
    output.count = moved
    return output
  }
}
