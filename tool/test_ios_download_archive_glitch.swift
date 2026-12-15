import Foundation

@main
struct ArchiveCheck {
  static func main() throws {
    let directory = URL(fileURLWithPath: CommandLine.arguments[1])
    let destination = URL(fileURLWithPath: CommandLine.arguments[2])
    let pages = (1...10).map { directory.appendingPathComponent(String(format: "%04d", $0)).path }
    let url = "https://example.com/chapter"
    let response = HTTPURLResponse(url: URL(string: url)!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    func receive(_ index: Int) throws {
      let temp = directory.appendingPathComponent("incoming")
      var bytes = Data([0xff, 0xd8, 0xff])
      bytes.append(Data(repeating: UInt8(index), count: 210000 * (index + 1)))
      try bytes.write(to: temp)
      try BackgroundDownloadFileGlitch.publish(temp, path: pages[index], url: url, kind: "image", response: response)
    }
    for index in [0, 4, 9] { try receive(index) }
    let pending = pages.indices.filter {
      !BackgroundDownloadFileGlitch.completedFileExists(path: pages[$0], url: url, kind: "image")
    }
    precondition(pending == [1, 2, 3, 5, 6, 7, 8])
    for index in pending { try receive(index) }
    let files = try BackgroundDownloadFileGlitch.archivePages(pages, skipped: 0)
    var entries = files.map { BackgroundDownloadArchiveGlitch.Entry(name: $0.lastPathComponent, file: $0) }
    entries.append(.init(name: "ComicInfo.xml", data: Data("<ComicInfo><Title>t</Title></ComicInfo>".utf8)))
    try! FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data("old".utf8).write(to: destination)
    try! BackgroundDownloadArchiveGlitch.write(entries, to: destination)
    precondition(!FileManager.default.fileExists(atPath: destination.path + ".glitch-part"))
    do {
      try BackgroundDownloadArchiveGlitch.write([.init(name: "missing.jpg", file: directory.appendingPathComponent("missing.jpg"))],
        to: destination.deletingLastPathComponent().appendingPathComponent("broken.cbz"))
      preconditionFailure("missing input must fail")
    } catch {}
    precondition(!FileManager.default.fileExists(atPath: destination.deletingLastPathComponent().appendingPathComponent("broken.cbz").path))
    let written = try! Data(contentsOf: destination)
    do {
      try BackgroundDownloadArchiveGlitch.write(entries + [.init(name: "missing.jpg", file: directory.appendingPathComponent("missing.jpg"))],
        to: destination)
      preconditionFailure("missing input must fail")
    } catch {}
    precondition(try! Data(contentsOf: destination) == written)
    precondition(!FileManager.default.fileExists(atPath: destination.deletingLastPathComponent().appendingPathComponent("broken.cbz.glitch-part").path))
    precondition(files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) })
    do {
      try BackgroundDownloadArchiveGlitch.write(entries, to: destination.deletingLastPathComponent())
      preconditionFailure("cannot replace a directory with an archive")
    } catch {}
    precondition(try! Data(contentsOf: destination) == written)
    do {
      try BackgroundDownloadArchiveGlitch.write([entries[0], .init(name: "missing")], to: destination)
      preconditionFailure("incomplete replacement must fail")
    } catch {}
    precondition(try! Data(contentsOf: destination) == written)
    precondition(!FileManager.default.fileExists(atPath: destination.path + ".glitch-part"))
    print("archive written")

  }
}
