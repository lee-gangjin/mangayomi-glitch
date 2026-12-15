import Flutter
import QuartzCore
import UIKit

final class BackgroundDownloadsGlitch: NSObject, URLSessionDownloadDelegate {
  static let shared = BackgroundDownloadsGlitch()
  static let identifier = (Bundle.main.bundleIdentifier ?? "me.espr.mangayomi") + ".images"
  static let foregroundTaskLimit = 20000
  static let backgroundTaskLimit = 128
  static let refillBatch = 256
  static let registerChunk = 2048
  private var taskLimit: Int { appActive || preparationActive ? Self.foregroundTaskLimit : Self.backgroundTaskLimit }

  struct Page: Codable {
    var url: String
    var path: String
    var relativePath: String?
    var headers: [String: String]
    var kind: String?
    var done = false
    var error: String?
    var taskKey: String?
    var attempts: Int?
    var received: Int64?
    var expected: Int64?
    var waiting: Bool?
    var resume: String?
    var fraction: Double {
      if done { return 1 }
      guard error == nil, let expected, expected > 0 else { return 0 }
      return min(0.99, max(0, Double(received ?? 0) / Double(expected)))
    }
  }
  struct Archive: Codable {
    var path: String
    var relativePath: String?
    var directory: String
    var directoryRelativePath: String?
    var comicInfo: String?
  }
  struct Merge: Codable {
    var output: String
    var outputRelativePath: String?
    var directory: String
    var directoryRelativePath: String?
    var url: String
    var segments: [BackgroundDownloadMergeGlitch.Segment]
  }
  struct Batch: Codable {
    enum State: String, Codable { case transferring, complete, failed }
    var title: String
    var generation: Int64?
    var series: String?
    var pages: [Page]
    var order: Int?
    var started: Bool?
    var alreadyDone: Int?
    var wifiOnly: Bool?
    var paused: Bool?
    var archive: Archive?
    var merge: Merge?
    var state: State? = .transferring
    var failure: String?
    var failureStatus: Int?
    var completedAt: Double?
    var phase: State { state ?? .transferring }
  }
  private struct QueueSession: Codable {
    var ids: [String] = []
    var done: [String] = []
    var waiting: [String]?
  }

  private let worker = DispatchQueue(label: "glitch.downloads", qos: .utility)
  private let workerKey = DispatchSpecificKey<Bool>()
  private var onWorker: Bool { DispatchQueue.getSpecific(key: workerKey) == true }
  private lazy var delegateQueue: OperationQueue = {
    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    queue.underlyingQueue = worker
    return queue
  }()
  private var batches: [String: Batch] = [:]
  private var queue = QueueSession()
  private var unprepared: [String] = []
  private var storageReady = false
  private var appActive = false
  private var preparationActive = false
  private var scheduling = false
  private var scheduleAgain = false
  private var scheduleCompletions: [() -> Void] = []
  private var registeredTasks: [Int: URLSessionTask] = [:]
  private var lastFullSchedule: CFTimeInterval = 0
  private var staleGraceUntil: CFTimeInterval = 0
  private var staleRetryScheduled = false
  private var completion: (() -> Void)?
  private var channel: FlutterMethodChannel?
  private var activityRefresh: DispatchWorkItem?
  private lazy var completionSaves = BackgroundDownloadCheckpointGlitch(queue: worker,
    write: { [weak self] ids in try self?.save(ids) },
    failed: { [weak self] ids, error in
      guard let self else { return }
      for id in ids {
        self.batches[id]?.state = .failed
        self.batches[id]?.failure = "Save: " + error.localizedDescription
      }
      NSLog("[GlitchDownloads] completion save failed: %@", error.localizedDescription)
      self.refreshLiveActivity(immediate: true)
      self.notifyChanged(force: true)
    })
  private var lastProgressUpdate = Date.distantPast
  private var changeNotified = Date.distantPast
  private lazy var stateURL: URL = {
    let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir.appendingPathComponent("glitch-ios-downloads.json")
  }()
  private lazy var store = BackgroundDownloadStoreGlitch<Batch>(
    directory: stateURL.deletingLastPathComponent().appendingPathComponent("glitch-download-records"), legacy: stateURL)
  private lazy var sessionURL: URL =
    stateURL.deletingLastPathComponent().appendingPathComponent("glitch-ios-downloads-session.json")
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.background(withIdentifier: Self.identifier)
    config.isDiscretionary = false
    config.sessionSendsLaunchEvents = true
    config.waitsForConnectivity = true
    config.httpMaximumConnectionsPerHost = 3
    return URLSession(configuration: config, delegate: self, delegateQueue: delegateQueue)
  }()

  override private init() {
    super.init()
    staleGraceUntil = CACurrentMediaTime() + 3
    worker.setSpecific(key: workerKey, value: true)
    appActive = UIApplication.shared.applicationState == .active
    worker.async { self.restoreState() }
    NotificationCenter.default.addObserver(self, selector: #selector(becameActive),
      name: UIApplication.didBecomeActiveNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(enteredBackground),
      name: UIApplication.didEnterBackgroundNotification, object: nil)
  }


  private func restoreState() {
    do {
      batches = try store.load()
      storageReady = true
      for id in batches.keys {
        for index in batches[id]!.pages.indices {
          let page = batches[id]!.pages[index]
          if let restored = BackgroundDownloadPathGlitch.restore(page.path, relative: page.relativePath) {
            batches[id]!.pages[index].path = restored
            batches[id]!.pages[index].relativePath = BackgroundDownloadPathGlitch.relative(restored)
          } else {
            batches[id]!.pages[index].error = "Saved download destination unavailable"
          }
        }
        if let archive = batches[id]!.archive {
          if let path = BackgroundDownloadPathGlitch.restore(archive.path, relative: archive.relativePath),
             let directory = BackgroundDownloadPathGlitch.restore(archive.directory, relative: archive.directoryRelativePath) {
            batches[id]!.archive?.path = path
            batches[id]!.archive?.directory = directory
          } else {
            batches[id]!.state = .failed
            batches[id]!.failure = "Saved archive destination unavailable"
          }
        }
        if let merge = batches[id]!.merge {
          if let output = BackgroundDownloadPathGlitch.restore(merge.output, relative: merge.outputRelativePath),
             let directory = BackgroundDownloadPathGlitch.restore(merge.directory, relative: merge.directoryRelativePath) {
            batches[id]!.merge?.output = output
            batches[id]!.merge?.directory = directory
          } else {
            batches[id]!.state = .failed
            batches[id]!.failure = "Saved merge destination unavailable"
          }
        }
      }
    } catch {
      storageReady = false
      NSLog("[GlitchDownloads] record restore failed: %@", error.localizedDescription)
    }
    if let data = try? Data(contentsOf: sessionURL),
       let saved = try? JSONDecoder().decode(QueueSession.self, from: data) {
      queue = saved
      unprepared = (saved.waiting ?? []).filter { batches[$0] == nil }
    }
  }

  private func save(_ ids: Set<String>? = nil) throws {
    for id in ids ?? Set(batches.keys) {
      if let batch = batches[id] { try store.put(id, batch) }
      completionSaves.saved(id)
    }
  }

  private func saveCompletedPage(_ id: String) { completionSaves.mark(id) }

  private func flushCompletedPages() { completionSaves.flush() }

  private func saveSession() {
    queue.waiting = unprepared
    try? JSONEncoder().encode(queue).write(to: sessionURL,
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }

  private func noteQueued(_ id: String) {
    guard !id.isEmpty, !queue.ids.contains(id) else { return }
    queue.ids.append(id)
    saveSession()
  }

  private func resetSessionIfIdle() {
    let pending = batches.values.contains { $0.phase == .complete || ($0.phase == .transferring && $0.paused != true) }
    if !pending && unprepared.isEmpty { queue = QueueSession() }
    saveSession()
  }


  func attach(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "com.kodjodevf.mangayomi.glitch/ios_downloads", binaryMessenger: messenger)
    channel = bridge
    DownloadRuntimeGlitch.shared.changed = { [weak self] active in
      self?.worker.async {
        guard let self else { return }
        self.preparationActive = active
        self.refreshLiveActivity()
      }
      self?.channel?.invokeMethod("runtimeChanged", arguments: active)
    }
    clearLegacyNotifications()
    worker.async {
      _ = self.session
      self.scheduleTransfers()
      self.refreshLiveActivity(allowStart: true)
    }
    bridge.setMethodCallHandler { [weak self] call, result in
      guard let self else { return }
      let args = call.arguments as? [String: Any] ?? [:]
      if call.method == "preparation" {
        DownloadRuntimeGlitch.shared.update(remaining: args["remaining"] as? Int ?? 0, total: args["total"] as? Int ?? 0,
          owner: args["translation"] as? Bool == true ? "translation" : "downloads")
        result(DownloadRuntimeGlitch.shared.active)
        return
      }
      if call.method == "runtime" {
        result(DownloadRuntimeGlitch.shared.active)
        return
      }
      let runtime = DownloadRuntimeGlitch.shared.active
      let reply = result
      let result: FlutterResult = { value in DispatchQueue.main.async { reply(value) } }
      self.worker.async {
        let id = args["id"] as? String ?? ""
        if ["ack", "cancel", "pause", "resume"].contains(call.method),
           let expected = (args["generation"] as? NSNumber)?.int64Value,
           let batch = self.batches[id], (batch.generation ?? 0) != expected {
          result(nil)
          return
        }
        switch call.method {
        case "enqueue": self.enqueue(id, args, result)
        case "snapshot": result(self.batches.keys.sorted().map { self.status($0)! })
        case "status":
          var state = self.status(id)
          state?["runtime"] = runtime
          result(state)
        case "queue": self.setUnprepared(args["ids"] as? [String] ?? []); result(nil)
        case "ack": self.remove(id, acknowledged: true, result)
        case "cancel": self.remove(id, acknowledged: false, result)
        case "pause": self.pause(id, result)
        case "resume": self.resume(id, result)
        case "reorder":
          do { try self.reorder(args["ids"] as? [String] ?? []); result(nil) }
          catch { result(self.failure(error)) }
        default: result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  private func notifyChanged(force: Bool = false) {
    guard force || Date().timeIntervalSince(changeNotified) >= 0.5 else { return }
    changeNotified = Date()
    DispatchQueue.main.async { self.channel?.invokeMethod("changed", arguments: nil) }
  }

  private func failure(_ error: Error) -> FlutterError {
    FlutterError(code: "background_download", message: error.localizedDescription, details: nil)
  }

  func handleEvents(_ identifier: String, completion: @escaping () -> Void) -> Bool {
    guard identifier == Self.identifier else { return false }
    worker.async {
      self.completion = completion
      self.staleGraceUntil = CACurrentMediaTime() + 3
      _ = self.session
      self.scheduleTransfers()
    }
    return true
  }

  @objc private func becameActive() {
    worker.async {
      self.appActive = true
      self.staleGraceUntil = CACurrentMediaTime() + 3
      if !self.storageReady { self.restoreState() }
      self.scheduleTransfers()
      self.refreshLiveActivity(allowStart: true)
      self.notifyChanged(force: true)
    }
  }

  @objc private func enteredBackground() {
    worker.async {
      self.appActive = false
      self.flushCompletedPages()
      self.refreshLiveActivity(immediate: true)
    }
  }


  func status(_ id: String) -> [String: Any]? {
    guard onWorker else { return worker.sync { status(id) } }
    guard let batch = batches[id] else { return nil }
    var done = 0, waiting = 0, registered = 0
    var progress = 0.0
    var firstError: String?
    var video: Double?
    for page in batch.pages {
      if page.kind == "video" { video = page.fraction }
      if page.done { done += 1 }
      if !page.done && page.waiting == true { waiting += 1 }
      if page.taskKey != nil || page.done { registered += 1 }
      progress += page.fraction
      if firstError == nil { firstError = page.error }
    }
    let base = batch.alreadyDone ?? 0
    var state: [String: Any] = ["id": id, "generation": batch.generation ?? 0, "state": batch.phase.rawValue,
      "done": done + base, "total": batch.pages.count + base,
      "progress": progress + Double(base),
      "waiting": waiting,
      "paused": batch.paused == true, "archive": batch.archive != nil,
      "images": batch.pages.allSatisfy { ($0.kind ?? "image") == "image" },
      "registered": registered]
    if let error = batch.failure ?? firstError { state["error"] = error }
    if let status = batch.failureStatus { state["httpStatus"] = status }
    if let video { state["video"] = video }
    return state
  }

  private func setUnprepared(_ ids: [String]) {
    unprepared = ids.filter { !$0.isEmpty && batches[$0] == nil }
    for id in unprepared { noteQueued(id) }
    resetSessionIfIdle()
    refreshLiveActivity(allowStart: true)
  }

  func enqueue(_ id: String, _ args: [String: Any], _ result: @escaping FlutterResult) {
    guard onWorker else { worker.async { self.enqueue(id, args, result) }; return }
    guard storageReady else {
      result(FlutterError(code: "download_storage_unavailable", message: "Download records are unavailable", details: nil)); return
    }
    guard !id.isEmpty, let raw = args["pages"] as? [[String: Any]], !raw.isEmpty else {
      result(FlutterError(code: "invalid_pages", message: "Missing pages", details: nil)); return
    }
    var pages: [Page] = []
    for (index, rawPage) in raw.enumerated() {
      guard let url = rawPage["url"] as? String, let address = URL(string: url),
            ["http", "https"].contains(address.scheme?.lowercased() ?? ""),
            let host = address.host, !host.isEmpty else {
        result(FlutterError(code: "invalid_page_url", message: "Download URL must be an absolute HTTP(S) URL", details: ["page": index + 1])); return
      }
      guard let rawPath = rawPage["fileName"] as? String,
            let path = BackgroundDownloadPathGlitch.resolve(rawPath) else {
        result(FlutterError(code: "invalid_page_path", message: "Download destination is outside the app container", details: ["page": index + 1])); return
      }
      guard BackgroundDownloadFileGlitch.validKind(rawPage["kind"] as? String) else {
        result(FlutterError(code: "invalid_file_kind", message: "Unsupported download type", details: nil)); return
      }
      pages.append(Page(url: url, path: path, relativePath: BackgroundDownloadPathGlitch.relative(path),
        headers: rawPage["headers"] as? [String: String] ?? [:], kind: rawPage["kind"] as? String))
    }
    var archive: Archive?
    if let rawArchive = args["archive"] as? [String: Any] {
      guard let rawPath = rawArchive["path"] as? String, let path = BackgroundDownloadPathGlitch.resolve(rawPath),
            let rawDirectory = rawArchive["directory"] as? String,
            let directory = BackgroundDownloadPathGlitch.resolve(rawDirectory) else {
        result(FlutterError(code: "invalid_archive_path", message: "Archive destination is outside the app container", details: nil)); return
      }
      archive = Archive(path: path, relativePath: BackgroundDownloadPathGlitch.relative(path), directory: directory,
        directoryRelativePath: BackgroundDownloadPathGlitch.relative(directory), comicInfo: rawArchive["comicInfo"] as? String)
    }
    var merge: Merge?
    if let rawMerge = args["merge"] as? [String: Any] {
      guard let rawOutput = rawMerge["output"] as? String, let output = BackgroundDownloadPathGlitch.resolve(rawOutput),
            let rawDirectory = rawMerge["directory"] as? String,
            let directory = BackgroundDownloadPathGlitch.resolve(rawDirectory),
            let rawSegments = rawMerge["segments"] as? [[String: Any]], !rawSegments.isEmpty else {
        result(FlutterError(code: "invalid_merge", message: "Merge destination is outside the app container", details: nil)); return
      }
      var segments: [BackgroundDownloadMergeGlitch.Segment] = []
      for rawSegment in rawSegments {
        guard let name = rawSegment["name"] as? String, !name.isEmpty, !name.contains("/"), name != ".." else {
          result(FlutterError(code: "invalid_merge", message: "Invalid segment name", details: nil)); return
        }
        segments.append(.init(name: name, key: rawSegment["key"] as? String, iv: rawSegment["iv"] as? String))
      }
      merge = Merge(output: output, outputRelativePath: BackgroundDownloadPathGlitch.relative(output), directory: directory,
        directoryRelativePath: BackgroundDownloadPathGlitch.relative(directory), url: rawMerge["url"] as? String ?? "",
        segments: segments)
    }
    let wifiOnly = args["wifiOnly"] as? Bool ?? false
    session.getAllTasks { tasks in
      self.worker.async {
        let tasks = self.currentTasks(tasks)
        let old = self.batches[id]
        var reused = Set<Int>()
        for index in pages.indices {
          let page = pages[index]
          if self.completedFileExists(page) {
            pages[index].done = true
            continue
          }
          if (old?.wifiOnly ?? false) == wifiOnly,
             let previous = old?.pages.first(where: { $0.path == page.path && $0.kind == page.kind && $0.url == page.url && $0.headers == page.headers }),
             let savedKey = previous.taskKey,
             let existing = tasks.first(where: { $0.taskDescription == savedKey && ($0.state == .running || $0.state == .suspended) }) {
            existing.taskDescription = id + ":" + String(index) + "|" + UUID().uuidString
            pages[index].taskKey = existing.taskDescription
            pages[index].attempts = previous.attempts
            pages[index].received = existing.countOfBytesReceived
            pages[index].expected = existing.countOfBytesExpectedToReceive
            pages[index].waiting = previous.waiting
            reused.insert(existing.taskIdentifier)
          }
        }
        tasks.filter { $0.taskDescription?.hasPrefix(id + ":") == true && !reused.contains($0.taskIdentifier) }.forEach { $0.cancel() }
        self.noteQueued(id)
        self.unprepared.removeAll { $0 == id }
        self.batches[id] = Batch(title: args["title"] as? String ?? "", generation: (args["generation"] as? NSNumber)?.int64Value, series: args["series"] as? String, pages: pages,
          order: old?.order ?? ((self.batches.values.compactMap { $0.order }.max() ?? 0) + 1),
          started: old?.started ?? !reused.isEmpty, alreadyDone: max(0, args["alreadyDone"] as? Int ?? 0),
          wifiOnly: wifiOnly, paused: false, archive: archive, merge: merge, state: .transferring)
        do { try self.save([id]) } catch { result(self.failure(error)); return }
        self.finalizeIfComplete(id)
        self.scheduleTransfers {
          self.refreshLiveActivity(allowStart: true)
          result(self.status(id))
        }
      }
    }
  }

  private func remove(_ id: String, acknowledged: Bool, _ result: @escaping FlutterResult) {
    let keys = Set(batches[id]?.pages.compactMap { $0.taskKey } ?? [])
    let known = batches.removeValue(forKey: id) != nil
    unprepared.removeAll { $0 == id }
    if acknowledged, known || queue.ids.contains(id) {
      if !queue.done.contains(id) { queue.done.append(id) }
    } else {
      queue.ids.removeAll { $0 == id }
      queue.done.removeAll { $0 == id }
    }
    resetSessionIfIdle()
    session.getAllTasks { tasks in
      tasks.filter { keys.contains($0.taskDescription ?? "") }.forEach { $0.cancel() }
    }
    do { try store.remove(id) } catch { result(failure(error)); return }
    refreshLiveActivity()
    scheduleTransfers()
    result(nil)
  }

  private func pause(_ id: String, _ result: @escaping FlutterResult) {
    guard batches[id] != nil else { result(nil); return }
    let keys = Set(batches[id]?.pages.compactMap { $0.taskKey } ?? [])
    var resumable: [String: Int] = [:]
    for (index, page) in batches[id]!.pages.enumerated() where page.kind == "video" && !page.done {
      if let key = page.taskKey { resumable[key] = index }
    }
    batches[id]?.paused = true
    for index in batches[id]!.pages.indices { batches[id]!.pages[index].taskKey = nil }
    do { try save([id]) } catch { result(failure(error)); return }
    session.getAllTasks { tasks in
      for task in tasks where keys.contains(task.taskDescription ?? "") {
        guard let index = resumable[task.taskDescription ?? ""], let download = task as? URLSessionDownloadTask else {
          task.cancel()
          continue
        }
        download.cancel { data in
          self.worker.async {
            guard let data, self.batches[id]?.paused == true, self.batches[id]?.pages.indices.contains(index) == true,
                  self.batches[id]?.pages[index].taskKey == nil else { return }
            self.batches[id]?.pages[index].resume = data.base64EncodedString()
            try? self.save([id])
          }
        }
      }
    }
    refreshLiveActivity()
    result(nil)
  }

  private func resume(_ id: String, _ result: @escaping FlutterResult) {
    guard batches[id] != nil else { result(nil); return }
    batches[id]?.paused = false
    if batches[id]?.phase == .failed {
      batches[id]?.state = .transferring
      batches[id]?.failure = nil
      batches[id]?.failureStatus = nil
      for index in batches[id]!.pages.indices {
        batches[id]!.pages[index].error = nil
        batches[id]!.pages[index].attempts = 0
      }
    }
    do { try save([id]) } catch { result(failure(error)); return }
    scheduleTransfers { result(nil) }
  }

  func reorder(_ ids: [String]) throws {
    guard onWorker else { return try worker.sync { try reorder(ids) } }
    let current = batches.keys.sorted { (batches[$0]?.order ?? 0) < (batches[$1]?.order ?? 0) }
    var seen = Set<String>()
    for (index, id) in (ids + current).filter({ seen.insert($0).inserted }).enumerated() {
      batches[id]?.order = index
    }
    try save()
    scheduleTransfers()
  }


  private func completedFileExists(_ page: Page) -> Bool {
    BackgroundDownloadFileGlitch.completedFileExists(path: page.path, url: page.url, kind: page.kind)
  }

  private func registerTask(_ id: String, _ index: Int, page: Page, wifiOnly: Bool) -> URLSessionTask? {
    guard let url = URL(string: page.url) else { return nil }
    var request = URLRequest(url: url)
    request.allHTTPHeaderFields = page.headers
    request.allowsCellularAccess = !wifiOnly
    let task: URLSessionDownloadTask
    if let data = page.resume.flatMap({ Data(base64Encoded: $0) }) {
      task = session.downloadTask(withResumeData: data)
    } else {
      task = session.downloadTask(with: request)
    }
    task.taskDescription = id + ":" + String(index) + "|" + UUID().uuidString
    registeredTasks[task.taskIdentifier] = task
    batches[id]?.pages[index].taskKey = task.taskDescription
    batches[id]?.pages[index].resume = nil
    return task
  }

  private func pageFor(_ task: URLSessionTask) -> (String, Int)? {
    guard let description = task.taskDescription else { return nil }
    let parts = description.components(separatedBy: "|")
    let key = parts[0].components(separatedBy: ":")
    guard parts.count == 2, key.count == 2, let index = Int(key[1]),
          let batch = batches[key[0]], batch.pages.indices.contains(index),
          batch.pages[index].taskKey == description, !batch.pages[index].done else { return nil }
    return (key[0], index)
  }

  private func currentTasks(_ snapshot: [URLSessionTask]) -> [URLSessionTask] {
    for task in snapshot where task.state != .completed {
      registeredTasks[task.taskIdentifier] = task
    }
    var tasks = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.taskIdentifier, $0) })
    registeredTasks.forEach { tasks[$0.key] = $0.value }
    return Array(tasks.values)
  }

  private func scheduleTransfers(completion: (() -> Void)? = nil) {
    guard storageReady else { completion?(); return }
    if let completion { scheduleCompletions.append(completion) }
    if scheduling { scheduleAgain = true; return }
    scheduling = true
    let began = CACurrentMediaTime()
    lastFullSchedule = began
    session.getAllTasks { tasks in
      self.worker.async {
        let enumerated = tasks.count
        let tasks = self.currentTasks(tasks)
        let active = tasks.filter {
          $0.state == .running || $0.state == .suspended ||
            ($0.state == .completed && self.registeredTasks[$0.taskIdentifier] != nil)
        }.sorted { $0.taskIdentifier < $1.taskIdentifier }
        var changed = Set<String>()
        var retained: [URLSessionTask] = []
        for task in active {
          if let (id, index) = self.pageFor(task), self.batches[id]?.paused != true, self.batches[id]?.phase == .transferring {
            if retained.count < Self.foregroundTaskLimit {
              retained.append(task)
              continue
            }
            self.batches[id]?.pages[index].taskKey = nil
            changed.insert(id)
          }
          task.cancel()
        }
        let slots = max(0, self.taskLimit - tasks.filter {
          $0.state != .completed || self.registeredTasks[$0.taskIdentifier] != nil
        }.count)
        let tasksByKey = Dictionary(retained.compactMap { task in task.taskDescription.map { ($0, task) } },
          uniquingKeysWith: { first, _ in first })
        let before = self.registeredTasks.count
        let more = self.registerPending(slots: slots, live: tasksByKey, reprioritize: true, changed: &changed)
        NSLog("[GlitchDownloads] schedule: enumerated=%d retained=%d registered=%d more=%d in %dms",
          enumerated, retained.count, self.registeredTasks.count - before, more ? 1 : 0,
          Int((CACurrentMediaTime() - began) * 1000))
        if more { self.scheduleRefill() }
        for id in self.batches.keys { self.finalizeIfComplete(id) }
        self.refreshLiveActivity()
        self.scheduling = false
        if self.scheduleAgain {
          self.scheduleAgain = false
          self.scheduleTransfers()
        } else {
          let callbacks = self.scheduleCompletions
          self.scheduleCompletions.removeAll()
          callbacks.forEach { $0() }
        }
      }
    }
  }

  @discardableResult
  private func registerPending(slots: Int, live: [String: URLSessionTask], reprioritize: Bool,
                               changed: inout Set<String>) -> Bool {
    var slots = slots
    var registered = 0
    var more = false
    let pending = batches.keys.filter { id in
      let batch = batches[id]!
      return batch.paused != true && batch.phase == .transferring && batch.pages.contains { !$0.done && $0.error == nil }
    }.sorted {
      let a = batches[$0]!, b = batches[$1]!
      if (a.started ?? false) != (b.started ?? false) { return a.started == true }
      if (a.order ?? 0) != (b.order ?? 0) { return (a.order ?? 0) < (b.order ?? 0) }
      return $0 < $1
    }
    var resume: [URLSessionTask] = []
    for (rank, id) in pending.enumerated() {
      guard let batch = batches[id] else { continue }
      for index in batch.pages.indices {
        let page = batch.pages[index]
        guard !page.done, page.error == nil else { continue }
        if let key = page.taskKey, let task = live[key], task.state != .canceling {
          batches[id]?.started = true
          if reprioritize {
            task.priority = max(0.1, 1 - Float(rank) * 0.01)
            if task.state == .suspended { resume.append(task) }
          }
          continue
        }
        if page.taskKey != nil && !reprioritize { continue }
        if page.taskKey != nil && CACurrentMediaTime() < staleGraceUntil {
          if !staleRetryScheduled {
            staleRetryScheduled = true
            worker.asyncAfter(deadline: .now() + 3.5) {
              self.staleRetryScheduled = false
              self.scheduleTransfers()
            }
          }
          continue
        }
        guard slots > 0, registered < Self.registerChunk else { more = true; continue }
        if completedFileExists(page) {
          batches[id]?.pages[index].done = true
          changed.insert(id)
          continue
        }
        guard let task = registerTask(id, index, page: page, wifiOnly: batch.wifiOnly ?? false) else { continue }
        slots -= 1
        registered += 1
        changed.insert(id)
        batches[id]?.started = true
        task.priority = max(0.1, 1 - Float(rank) * 0.01)
        resume.append(task)
      }
    }
    do {
      try save(changed)
      resume.forEach { $0.resume() }
    } catch {
      for task in resume {
        if let (id, index) = pageFor(task) {
          batches[id]?.pages[index].error = error.localizedDescription
          batches[id]?.state = .failed
          batches[id]?.failure = "Save: " + error.localizedDescription
        }
        task.cancel()
      }
      notifyChanged(force: true)
    }
    return more
  }

  private func refillTransfers(force: Bool = false) {
    guard storageReady, !scheduling else { return }
    if CACurrentMediaTime() - lastFullSchedule > 60 { scheduleTransfers(); return }
    let active = registeredTasks.count
    let free = taskLimit - active
    guard force || free >= Self.refillBatch || active < Self.refillBatch else { return }
    guard free > 0 else { return }
    let live = Dictionary(registeredTasks.values.compactMap { task in task.taskDescription.map { ($0, task) } },
      uniquingKeysWith: { first, _ in first })
    var changed = Set<String>()
    let before = registeredTasks.count
    let more = registerPending(slots: free, live: live, reprioritize: false, changed: &changed)
    if registeredTasks.count != before {
      NSLog("[GlitchDownloads] refill: active=%d registered=%d more=%d", before, registeredTasks.count - before, more ? 1 : 0)
    }
    for id in changed { finalizeIfComplete(id) }
    if !changed.isEmpty { refreshLiveActivity() }
    if more { scheduleRefill() }
  }

  private func scheduleRefill() {
    worker.async { self.refillTransfers(force: true) }
  }

  private func retry(_ id: String, _ index: Int, status: Int? = nil, error: NSError? = nil,
    retryAfter: String? = nil) -> Bool {
    guard let batch = batches[id], batch.phase == .transferring else { return false }
    let page = batch.pages[index]
    let attempts = page.attempts ?? 0
    guard BackgroundDownloadRetryGlitch.shouldRetry(attempts: attempts, status: status, error: error),
          let task = registerTask(id, index, page: page, wifiOnly: batch.wifiOnly ?? false) else { return false }
    task.earliestBeginDate = Date().addingTimeInterval(
      BackgroundDownloadRetryGlitch.delay(attempts: attempts, retryAfter: retryAfter))
    batches[id]?.pages[index].attempts = attempts + 1
    batches[id]?.pages[index].received = 0
    batches[id]?.pages[index].expected = nil
    batches[id]?.pages[index].waiting = true
    do { try save([id]) } catch { task.cancel(); return false }
    task.resume()
    refreshLiveActivity()
    return true
  }

  private func fail(_ id: String, _ index: Int, _ message: String) {
    batches[id]?.pages[index].error = message
    batches[id]?.pages[index].waiting = false
    batches[id]?.state = .failed
    batches[id]?.failure = "File \(index + 1): \(message)"
    try? save([id])
    NSLog("[GlitchDownloads] chapter failed; file=%d reason=%@", index + 1, message)
    refreshLiveActivity()
    notifyChanged(force: true)
  }

  private func finalizeIfComplete(_ id: String) {
    guard let batch = batches[id], batch.phase == .transferring, batch.paused != true,
          !batch.pages.isEmpty, batch.pages.allSatisfy({ $0.done }) else { return }
    if let archive = batch.archive {
      do {
        try writeArchive(archive, pages: batch.pages, skipped: batch.alreadyDone ?? 0)
      } catch {
        batches[id]?.state = .failed
        batches[id]?.failure = "Archive: " + error.localizedDescription
        try? save([id])
        NSLog("[GlitchDownloads] archive failed: %@", error.localizedDescription)
        refreshLiveActivity()
        notifyChanged(force: true)
        return
      }
    }
    if let merge = batch.merge {
      do {
        try writeMerge(merge)
      } catch {
        batches[id]?.state = .failed
        batches[id]?.failure = "Merge: " + error.localizedDescription
        try? save([id])
        NSLog("[GlitchDownloads] merge failed: %@", error.localizedDescription)
        refreshLiveActivity()
        notifyChanged(force: true)
        return
      }
    }
    batches[id]?.state = .complete
    batches[id]?.completedAt = Date().timeIntervalSince1970
    do { try save([id]) } catch {
      batches[id]?.state = .transferring
      batches[id]?.completedAt = nil
      NSLog("[GlitchDownloads] completion checkpoint failed: %@", error.localizedDescription)
      return
    }
    if !queue.done.contains(id) { queue.done.append(id) }
    saveSession()
    NSLog("[GlitchDownloads] chapter complete; files=%d archive=%d", batch.pages.count, batch.archive == nil ? 0 : 1)
    refreshLiveActivity()
    notifyChanged(force: true)
  }

  private func writeArchive(_ archive: Archive, pages: [Page], skipped: Int) throws {
    if FileManager.default.fileExists(atPath: archive.path) && !FileManager.default.fileExists(atPath: archive.directory) {
      return
    }
    guard pages.allSatisfy({ $0.kind == nil || $0.kind == "image" }) else {
      throw NSError(domain: "GlitchDownload", code: 4, userInfo: [NSLocalizedDescriptionKey: "Page file missing"])
    }
    var entries = try BackgroundDownloadFileGlitch.archivePages(pages.map { $0.path }, skipped: skipped)
      .map { BackgroundDownloadArchiveGlitch.Entry(name: $0.lastPathComponent, file: $0) }
    if let comicInfo = archive.comicInfo, !comicInfo.isEmpty {
      entries.append(.init(name: "ComicInfo.xml", data: Data(comicInfo.utf8)))
    }
    try BackgroundDownloadArchiveGlitch.write(entries, to: URL(fileURLWithPath: archive.path))
    try? FileManager.default.removeItem(atPath: archive.directory)
  }

  private func writeMerge(_ merge: Merge) throws {
    let receipt = URL(fileURLWithPath: merge.output + ".complete-glitch")
    if FileManager.default.fileExists(atPath: merge.output), FileManager.default.fileExists(atPath: receipt.path),
       !FileManager.default.fileExists(atPath: merge.directory) {
      return
    }
    try? FileManager.default.removeItem(at: receipt)
    try BackgroundDownloadMergeGlitch.write(merge.segments, directory: merge.directory, to: merge.output)
    let attributes = try FileManager.default.attributesOfItem(atPath: merge.output)
    let record: [String: Any] = ["url": merge.url, "size": attributes[.size] as? NSNumber ?? 0]
    try JSONSerialization.data(withJSONObject: record).write(to: receipt,
      options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    try? FileManager.default.removeItem(atPath: merge.directory)
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
    guard let (id, index) = pageFor(downloadTask) else { return }
    batches[id]?.pages[index].received = totalBytesWritten
    batches[id]?.pages[index].expected = totalBytesExpectedToWrite
    batches[id]?.pages[index].waiting = false
    if Date().timeIntervalSince(lastProgressUpdate) >= 1 {
      lastProgressUpdate = Date()
      refreshLiveActivity()
    }
  }

  func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
    guard let (id, index) = pageFor(task) else { return }
    batches[id]?.pages[index].waiting = true
    refreshLiveActivity()
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
    guard let (id, index) = pageFor(downloadTask) else { return }
    do {
      let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
      guard (200...299).contains(status) else {
        let retryAfter = (downloadTask.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After")
        if retry(id, index, status: status, retryAfter: retryAfter) { return }
        throw NSError(domain: "GlitchDownload", code: status, userInfo: [NSLocalizedDescriptionKey: "HTTP \(status)"])
      }
      let page = batches[id]!.pages[index]
      guard let response = downloadTask.response as? HTTPURLResponse else { throw NSError(domain: "GlitchDownload", code: 2) }
      try BackgroundDownloadFileGlitch.publish(location, path: page.path, url: page.url, kind: page.kind, response: response)
      batches[id]!.pages[index].done = true
      batches[id]!.pages[index].waiting = false
      batches[id]!.pages[index].taskKey = nil
      saveCompletedPage(id)
      finalizeIfComplete(id)
      notifyChanged()
    } catch {
      let failure = error as NSError
      if failure.domain == "GlitchDownload" && (400..<500).contains(failure.code) {
        batches[id]?.failureStatus = failure.code
      }
      fail(id, index, error.localizedDescription)
    }
    refreshLiveActivity()
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    registeredTasks.removeValue(forKey: task.taskIdentifier)
    defer { refillTransfers() }
    guard let error, let (id, index) = pageFor(task) else { return }
    if (error as NSError).code == NSURLErrorCancelled && batches[id]?.pages[index].taskKey != task.taskDescription { return }
    if batches[id]?.pages[index].kind == "video",
       let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
      batches[id]?.pages[index].resume = data.base64EncodedString()
    }
    if (error as NSError).userInfo[NSURLErrorBackgroundTaskCancelledReasonKey] as? Int == NSURLErrorCancelledReasonUserForceQuitApplication {
      batches[id]?.pages[index].taskKey = nil
      try? save([id])
      return
    }
    if retry(id, index, error: error as NSError) { return }
    fail(id, index, error.localizedDescription)
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    let callback = completion
    completion = nil
    scheduleTransfers {
      self.flushCompletedPages()
      self.refreshLiveActivity(immediate: true)
      Task { @MainActor in
        await DownloadLiveActivityGlitch.shared.flush()
        callback?()
      }
    }
  }


  private func transferRank(_ batch: Batch) -> Int {
    (batch.started == true ? 0 : 1 << 20) + (batch.order ?? 0)
  }

  private func refreshLiveActivity(allowStart: Bool = false, immediate: Bool = false) {
    if !allowStart && !immediate {
      guard activityRefresh == nil else { return }
      let work = DispatchWorkItem { [weak self] in self?.refreshLiveActivity(immediate: true) }
      activityRefresh = work
      worker.asyncAfter(deadline: .now() + 0.5, execute: work)
      return
    }
    activityRefresh?.cancel()
    activityRefresh = nil
    let pending = batches.values.filter { $0.phase != .complete }
    var summary = DownloadActivityStateGlitch.summarize(pending.map { batch in
      var completed = 0, waiting = 0, failures = 0
      var partial = 0.0
      for page in batch.pages {
        if page.done { completed += 1 }
        else { partial += page.fraction; if page.waiting == true { waiting += 1 } }
        if page.error != nil { failures += 1 }
      }
      return .init(title: batch.title, series: batch.series, order: transferRank(batch),
        completed: (batch.alreadyDone ?? 0) + completed,
        total: (batch.alreadyDone ?? 0) + batch.pages.count,
        failed: batch.paused == true || batch.phase == .failed,
        partial: partial, waiting: waiting, failures: failures)
    })
    let finishing = batches.values.filter { $0.phase == .complete && $0.pages.contains { ($0.kind ?? "image") != "image" } }.count
    summary = DownloadActivityStateGlitch.includingPreparation(summary, count: unprepared.count + finishing,
      requiresForeground: !appActive && !preparationActive)
    let done = Set(queue.done)
    summary = DownloadActivityStateGlitch.includingQueue(summary, done: queue.ids.filter { done.contains($0) }.count,
      total: max(queue.ids.count, pending.count + unprepared.count + queue.done.count))
    let snapshot = summary
    DispatchQueue.main.async {
      DownloadLiveActivityGlitch.shared.update(snapshot, allowStart: allowStart)
    }
  }

  private func clearLegacyNotifications() {
    let center = UNUserNotificationCenter.current()
    center.getDeliveredNotifications { notices in
      center.removeDeliveredNotifications(withIdentifiers: notices.map { $0.request.identifier }.filter { $0.hasPrefix("glitch-download-") })
    }
    center.getPendingNotificationRequests { notices in
      center.removePendingNotificationRequests(withIdentifiers: notices.map { $0.identifier }.filter { $0.hasPrefix("glitch-download-") })
    }
  }
}
