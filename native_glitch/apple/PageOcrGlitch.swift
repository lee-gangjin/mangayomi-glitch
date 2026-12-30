import CoreGraphics
import CoreML
import Foundation
#if os(iOS)
import Flutter
import UIKit
#else
import FlutterMacOS
#endif

final class PageOcrChannelGlitch: @unchecked Sendable {
  static let shared = PageOcrChannelGlitch()
  private let queue = DispatchQueue(label: "glitch.page_ocr", qos: .userInitiated)
  private var directory: String?
  private var detector: MLModel?
  private var prefill: MLModel?
  private var decode: MLModel?
  private var kCache: MLMultiArray?
  private var vCache: MLMultiArray?
  private var pageURL: String?
  private var page: CGImage?
  #if os(iOS)
  private var observer: NSObjectProtocol?
  #endif

  func attach(_ messenger: FlutterBinaryMessenger) {
    startup = Self.vmSnapshot("startup").line
    #if os(iOS)
    if let observer { NotificationCenter.default.removeObserver(observer) }
    observer = NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [self] _ in
      queue.async { self.unload() }
    }
    #endif
    let channel = FlutterMethodChannel(name: "glitch/page_ocr", binaryMessenger: messenger)
    channel.setMethodCallHandler { [self] call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      if call.method == "supported" {
        if #available(iOS 17, macOS 14, *) { result(true) } else { result(false) }
        return
      }
      if call.method == "report" { return queue.async { self.report(result) } }
      queue.async {
        do {
          let value = try self.handle(call.method, args)
          DispatchQueue.main.async { result(value) }
        } catch {
          let text = call.method == "load" || self.diagnosis.isEmpty ? "\(error)" : "\(error)\n\(self.diagnosis)\ngap now=\(Self.vmSnapshot("failure").gap) MiB"
          DispatchQueue.main.async { result(FlutterError(code: call.method, message: text, details: nil)) }
        }
      }
    }
  }

  static func half(_ bits: UInt16) -> Float {
    let sign: UInt32 = UInt32(bits & 0x8000) << 16
    let exponent = Int((bits >> 10) & 0x1F)
    let mantissa = UInt32(bits & 0x3FF)
    if exponent == 0 {
      return Float(bitPattern: sign) + Float(sign == 0 ? 1 : -1) * Float(mantissa) * Float(1.0 / 16777216.0)
    }
    if exponent == 31 { return mantissa == 0 ? (sign == 0 ? .infinity : -.infinity) : .nan }
    return Float(bitPattern: sign | UInt32(exponent + 112) << 23 | mantissa << 13)
  }

  struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
  }

  private func handle(_ method: String, _ args: [String: Any]) throws -> Any? {
    switch method {
    case "load":
      guard let dir = args["dir"] as? String else { throw Failure("args") }
      return try load(dir, args["units"] as? String ?? "auto", args["decode"] as? String ?? "auto")
    case "detect":
      guard let source = args["source"] as? String, let width = args["width"] as? Int, let height = args["height"] as? Int else { throw Failure("args") }
      return try detect(source, width: width, height: height)
    case "crops":
      guard let source = args["source"] as? String, let rects = args["rects"] as? [[Double]], let sizes = args["sizes"] as? [[Int]] else { throw Failure("args") }
      return try crops(source, rects: rects, sizes: sizes)
    case "plain":
      guard let source = args["source"] as? String, let rects = args["rects"] as? [[Double]] else { throw Failure("args") }
      return try plain(source, rects: rects)
    case "prefill":
      return try prefill(args)
    case "decode":
      return try decodeStep(args)
    default:
      throw Failure("unsupported")
    }
  }

  private static func units(_ choice: String) -> [(String, MLComputeUnits)] {
    choice == "cpu" ? [("cpuOnly", .cpuOnly)] : [("cpuAndGPU", .cpuAndGPU), ("cpuOnly", .cpuOnly)]
  }

  private var choice = "auto"
  private var decodeChoice = "auto"
  private var loaded: [(String, URL, String, MLComputeUnits)] = []
  private var pending: [String]?
  private var plans: [String: [String]] = [:]

  private static var specFolder: String? {
    Bundle.main.path(forResource: FlutterDartProject.lookupKey(forAsset: "assets/ocr_spec_glitch"), ofType: nil)
  }

  private func open(_ label: String, _ url: URL, into report: inout [String]) -> MLModel? {
    for (units, computeUnits) in Self.units(label.hasPrefix("nova_decode") && decodeChoice != "auto" ? decodeChoice : choice) {
      let configuration = MLModelConfiguration()
      configuration.computeUnits = computeUnits
      let started = Date()
      do {
        let model = try MLModel(contentsOf: url, configuration: configuration)
        report.append("\(label) \(units): ok \(Int(Date().timeIntervalSince(started) * 1000)) ms")
        loaded.append((label, url, units, computeUnits))
        return model
      } catch {
        report.append("\(label) \(units): \(error) \(Int(Date().timeIntervalSince(started) * 1000)) ms")
      }
    }
    return nil
  }

  private var startup = ""
  private var diagnosis = ""
  private var state = "coreml"

  static func vmSnapshot(_ label: String) -> (line: String, jumbo: Bool, gap: UInt64) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    var address: vm_address_t = 0
    var mapped: UInt64 = 0, regions = 0, largestGap: UInt64 = 0, last: UInt64 = 0
    var largest: [(UInt64, String)] = []
    while true {
      var size: vm_size_t = 0
      var depth: natural_t = 0
      var region = vm_region_submap_info_64()
      var regionCount = mach_msg_type_number_t(MemoryLayout<vm_region_submap_info_64>.size / MemoryLayout<Int32>.size)
      let result = withUnsafeMutablePointer(to: &region) { $0.withMemoryRebound(to: Int32.self, capacity: Int(regionCount)) { vm_region_recurse_64(mach_task_self_, &address, &size, &depth, $0, &regionCount) } }
      if result != KERN_SUCCESS { break }
      let (end, overflow) = address.addingReportingOverflow(size)
      guard size > 0, !overflow, UInt64(end) > last else { break }
      let start = UInt64(address)
      if start > last { largestGap = max(largestGap, start - last) }
      mapped += UInt64(end) - max(start, last)
      regions += 1
      last = UInt64(end)
      let kind = region.is_submap != 0 ? "submap" : region.external_pager != 0 ? "file" : "anon"
      largest.append((UInt64(size), "\(UInt64(size) >> 20) MiB@\(String(address >> 20, radix: 16))M \(kind) tag \(region.user_tag) prot \(region.protection)"))
      if largest.count > 12 {
        largest.sort { $0.0 > $1.0 }
        largest.removeLast(largest.count - 6)
      }
      address = vm_address_t(last)
    }
    largest.sort { $0.0 > $1.0 }
    var reserve: [String] = []
    var jumbo = false
    for mb in [256, 1024, 4096, 16384] {
      let pointer = mmap(nil, mb << 20, PROT_NONE, MAP_ANON | MAP_PRIVATE, -1, 0)
      reserve.append("\(mb):\(pointer == MAP_FAILED ? "fail" : "ok")")
      if pointer != MAP_FAILED {
        munmap(pointer, mb << 20)
        if mb == 16384 { jumbo = true }
      }
    }
    let line = "vm \(label): virtual \(info.virtual_size >> 20) MiB, footprint \(info.phys_footprint >> 20) MiB, regions \(regions), mapped \(mapped >> 20) MiB, top \(last >> 20) MiB, largest gap \(largestGap >> 20) MiB; reserve \(reserve.joined(separator: " ")); largest \(largest.prefix(6).map { $0.1 }.joined(separator: " | "))"
    return (line, jumbo, largestGap >> 20)
  }

  private func compile(_ spec: URL, weights: URL) throws -> URL {
    let fm = FileManager.default
    let package = fm.temporaryDirectory.appendingPathComponent("glitch-ocr-\(UUID().uuidString)/\(spec.lastPathComponent)")
    try fm.createDirectory(at: package.deletingLastPathComponent(), withIntermediateDirectories: true)
    try fm.copyItem(at: spec, to: package)
    let folder = package.appendingPathComponent("Data/com.apple.CoreML/weights")
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    try fm.linkItem(at: weights, to: folder.appendingPathComponent("weight.bin"))
    defer { try? fm.removeItem(at: package.deletingLastPathComponent()) }
    return try MLModel.compileModel(at: package)
  }

  private func load(_ dir: String, _ choice: String, _ decodeChoice: String) throws -> String {
    if directory == dir, self.choice == choice, self.decodeChoice == decodeChoice, detector != nil { return state }
    unload()
    self.choice = choice
    self.decodeChoice = decodeChoice
    let fm = FileManager.default
    let started = Date()
    let before = Self.vmSnapshot("before load")
    var report = ["load units=\(choice) decode=\(decodeChoice) jumbo=\(before.jumbo ? "yes" : "no") gap=\(before.gap) MiB"]
    func model(_ name: String) -> MLModel? {
      let precompiled = URL(fileURLWithPath: "\(dir)/\(name).mlmodelc")
      let cached = URL(fileURLWithPath: "\(dir)/\(name)-device.mlmodelc")
      if let model = open(name, precompiled, into: &report) { return model }
      if fm.fileExists(atPath: cached.path), let model = open("\(name) device", cached, into: &report) { return model }
      guard let folder = Self.specFolder else { return nil }
      let spec = URL(fileURLWithPath: "\(folder)/\(name).mlpackage")
      guard fm.fileExists(atPath: spec.path) else { return nil }
      do {
        let compiled = try compile(spec, weights: precompiled.appendingPathComponent("weights/weight.bin"))
        try? fm.removeItem(at: cached)
        try fm.moveItem(at: compiled, to: cached)
      } catch {
        report.append("\(name) device compile: \(error)")
        return nil
      }
      if let model = open("\(name) device", cached, into: &report) { return model }
      try? fm.removeItem(at: cached)
      return nil
    }
    let det = model("det"), prefill = model("nova_prefill"), decode = model("nova_decode")
    guard let det, let prefill, let decode else {
      let text = (report + [startup, before.line, Self.vmSnapshot("after failure").line]).joined(separator: "\n")
      loaded = []
      throw Failure(text)
    }
    detector = det
    self.prefill = prefill
    self.decode = decode
    directory = dir
    let units = loaded.map { $0.2 }
    state = "coreml units=\(Set(units).count == 1 ? units[0] : zip(loaded.map { $0.0 }, units).map { "\($0):\($1)" }.joined(separator: ","))"
    diagnosis = ([report[0], state] + report.dropFirst().filter { !$0.contains(": ok ") }).joined(separator: "\n")
    report.append("loaded \(Int(Date().timeIntervalSince(started) * 1000)) ms, \(Self.vmSnapshot("after load").line)")
    pending = report
    return state
  }

  private func report(_ result: @escaping FlutterResult) {
    guard let lines = pending else { return DispatchQueue.main.async { result([]) } }
    pending = nil
    let key = "\(directory ?? "")|\(choice)|\(decodeChoice)"
    if let plans = plans[key] { return DispatchQueue.main.async { result(lines + plans) } }
    let models = loaded
    Task.detached(priority: .utility) { [queue] in
      var plans: [String] = []
      for (name, url, units, computeUnits) in models { plans.append(await Self.plan(name, url, units, computeUnits)) }
      queue.async { self.plans[key] = plans }
      DispatchQueue.main.async { result(lines + plans) }
    }
  }

  private static func plan(_ name: String, _ url: URL, _ units: String, _ computeUnits: MLComputeUnits) async -> String {
    guard #available(iOS 17.4, macOS 14.4, *) else { return "plan \(name) units=\(units) unavailable" }
    let configuration = MLModelConfiguration()
    configuration.computeUnits = computeUnits
    let started = Date()
    do {
      let plan = try await MLComputePlan.load(contentsOf: url, configuration: configuration)
      var counts: [String: Int] = [:]
      func count(_ usage: MLComputePlan.DeviceUsage?) {
        guard let usage else { return counts["none", default: 0] += 1 }
        switch usage.preferred {
        case .cpu: counts["cpu", default: 0] += 1
        case .gpu: counts["gpu", default: 0] += 1
        case .neuralEngine: counts["ne", default: 0] += 1
        @unknown default: counts["other", default: 0] += 1
        }
      }
      switch plan.modelStructure {
      case .program(let program):
        for function in program.functions.values { for operation in function.block.operations { count(plan.deviceUsage(for: operation)) } }
      case .neuralNetwork(let network):
        for layer in network.layers { count(plan.deviceUsage(for: layer)) }
      default:
        return "plan \(name) units=\(units) structure unsupported"
      }
      return "plan \(name) units=\(units) ne=\(counts["ne"] ?? 0) gpu=\(counts["gpu"] ?? 0) cpu=\(counts["cpu"] ?? 0) none=\(counts["none"] ?? 0) other=\(counts["other"] ?? 0) \(Int(Date().timeIntervalSince(started) * 1000)) ms"
    } catch {
      return "plan \(name) units=\(units) \(error) \(Int(Date().timeIntervalSince(started) * 1000)) ms"
    }
  }

  private func unload() {
    detector = nil
    prefill = nil
    decode = nil
    kCache = nil
    vCache = nil
    page = nil
    pageURL = nil
    directory = nil
    loaded = []
  }

  private func image(_ source: String, fresh: Bool = false) throws -> CGImage {
    if !fresh, pageURL == source, let page { return page }
    page = nil
    pageURL = nil
    guard let input = CGImageSourceCreateWithURL(URL(fileURLWithPath: source) as CFURL, nil),
          let decoded = CGImageSourceCreateImageAtIndex(input, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
          let bitmap = UpscaleBitmapGlitch.context(width: decoded.width, height: decoded.height) else { throw Failure("decode") }
    bitmap.draw(decoded, in: CGRect(x: 0, y: 0, width: decoded.width, height: decoded.height))
    guard let image = bitmap.makeImage() else { throw Failure("decode") }
    pageURL = source
    page = image
    return image
  }

  private func draw(_ image: CGImage, rect: CGRect?, width: Int, height: Int) throws -> CGContext {
    guard let bitmap = UpscaleBitmapGlitch.context(width: width, height: height) else { throw Failure("bitmap") }
    bitmap.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
    bitmap.interpolationQuality = .medium
    let part: CGImage
    if let rect {
      guard let cropped = image.cropping(to: rect) else { throw Failure("crop") }
      part = cropped
    } else {
      part = image
    }
    bitmap.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
    return bitmap
  }

  private func detect(_ source: String, width: Int, height: Int) throws -> [String: Any] {
    guard let detector else { throw Failure("not_loaded") }
    let image = try image(source, fresh: true)
    let scale = min(Double(width) / Double(image.width), Double(height) / Double(image.height))
    let rw = max(32, Int(Double(image.width) * scale) / 32 * 32)
    let rh = max(32, Int(Double(image.height) * scale) / 32 * 32)
    let bitmap = try draw(image, rect: nil, width: rw, height: rh)
    guard let rgba = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure("bitmap") }
    let array = try MLMultiArray(shape: [1, 3, height, width] as [NSNumber], dataType: .float32)
    let data = array.dataPointer.assumingMemoryBound(to: Float.self)
    let plane = width * height
    for i in 0..<(3 * plane) { data[i] = 1 }
    for y in 0..<rh {
      for x in 0..<rw {
        let p = (y * rw + x) * 4
        for c in 0..<3 { data[c * plane + y * width + x] = (Float(rgba[p + c]) / 255 - 0.5) / 0.5 }
      }
    }
    let output = try detector.prediction(from: MLDictionaryFeatureProvider(dictionary: ["x": MLFeatureValue(multiArray: array)]))
    guard let prob = output.featureValue(for: "prob")?.multiArrayValue else { throw Failure("output") }
    var values = [Float](repeating: 0, count: rw * rh)
    let strides = prob.strides.map { $0.intValue }
    let shape = prob.shape.map { $0.intValue }
    guard shape.count == 4 else { throw Failure("shape") }
    switch prob.dataType {
    case .float32:
      let source = prob.dataPointer.assumingMemoryBound(to: Float.self)
      for y in 0..<rh { for x in 0..<rw { values[y * rw + x] = source[y * strides[2] + x * strides[3]] } }
    default:
      let source = prob.dataPointer.assumingMemoryBound(to: UInt16.self)
      for y in 0..<rh { for x in 0..<rw { values[y * rw + x] = Self.half(source[y * strides[2] + x * strides[3]]) } }
    }
    return ["width": image.width, "height": image.height, "rw": rw, "rh": rh,
            "prob": FlutterStandardTypedData(float32: values.withUnsafeBufferPointer { Data(buffer: $0) })]
  }

  private func crops(_ source: String, rects: [[Double]], sizes: [[Int]]) throws -> [FlutterStandardTypedData] {
    let image = try image(source)
    var out: [FlutterStandardTypedData] = []
    for (rect, size) in zip(rects, sizes) {
      let bitmap = try draw(image, rect: CGRect(x: rect[0], y: rect[1], width: rect[2] - rect[0], height: rect[3] - rect[1]), width: size[0], height: size[1])
      guard let rgba = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure("bitmap") }
      var rgb = [UInt8](repeating: 0, count: size[0] * size[1] * 3)
      for i in 0..<(size[0] * size[1]) { rgb[i * 3] = rgba[i * 4]; rgb[i * 3 + 1] = rgba[i * 4 + 1]; rgb[i * 3 + 2] = rgba[i * 4 + 2] }
      out.append(FlutterStandardTypedData(bytes: Data(rgb)))
    }
    return out
  }

  private func plain(_ source: String, rects: [[Double]]) throws -> [Bool] {
    let image = try image(source)
    return try rects.map { rect in
      let w = max(1, Int(rect[2] - rect[0])), h = max(1, Int(rect[3] - rect[1]))
      let bitmap = try draw(image, rect: CGRect(x: rect[0], y: rect[1], width: Double(w), height: Double(h)), width: w, height: h)
      guard let rgba = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure("bitmap") }
      var bright = 0
      for i in 0..<(w * h) {
        let luma = (Int(rgba[i * 4]) * 299 + Int(rgba[i * 4 + 1]) * 587 + Int(rgba[i * 4 + 2]) * 114) / 1000
        if luma >= 240 { bright += 1 }
      }
      return bright * 4 >= w * h * 3
    }
  }

  private func array(_ args: [String: Any], _ name: String, _ shape: [Int], int: Bool = false) throws -> MLMultiArray {
    guard let data = args[name] as? FlutterStandardTypedData else { throw Failure("args \(name)") }
    let array = try MLMultiArray(shape: shape as [NSNumber], dataType: int ? .int32 : .float32)
    guard data.data.count == array.count * 4 else { throw Failure("size \(name)") }
    data.data.withUnsafeBytes { bytes in
      _ = memcpy(array.dataPointer, bytes.baseAddress!, data.data.count)
    }
    return array
  }

  private func scalar(_ value: Int, shape: [Int]) throws -> MLMultiArray {
    let array = try MLMultiArray(shape: shape as [NSNumber], dataType: .int32)
    array.dataPointer.assumingMemoryBound(to: Int32.self)[0] = Int32(value)
    return array
  }

  private func argmax(_ output: MLFeatureProvider) throws -> Int {
    guard let logits = output.featureValue(for: "logits")?.multiArrayValue else { throw Failure("logits") }
    let count = logits.count
    var best = 0
    var bestValue = -Float.infinity
    switch logits.dataType {
    case .float32:
      let p = logits.dataPointer.assumingMemoryBound(to: Float.self)
      for i in 0..<count where p[i] > bestValue { bestValue = p[i]; best = i }
    default:
      let p = logits.dataPointer.assumingMemoryBound(to: UInt16.self)
      for i in 0..<count {
        let v = Self.half(p[i])
        if v > bestValue { bestValue = v; best = i }
      }
    }
    return best
  }

  private func prefill(_ args: [String: Any]) throws -> Int {
    guard let prefill else { throw Failure("not_loaded") }
    guard let bos = args["bos"] as? Int else { throw Failure("args") }
    let n = 256, l = 128
    let inputs: [String: MLFeatureValue] = [
      "pixel_values": MLFeatureValue(multiArray: try array(args, "pixel_values", [1, n, 768])),
      "pos_embeds": MLFeatureValue(multiArray: try array(args, "pos_embeds", [1, n, 768])),
      "bos_ids": MLFeatureValue(multiArray: try scalar(bos, shape: [1, 1])),
      "vis_attn_mask": MLFeatureValue(multiArray: try array(args, "vis_attn_mask", [1, 1, 1, n])),
      "unshuffle_idx": MLFeatureValue(multiArray: try array(args, "unshuffle_idx", [1, l * 4], int: true)),
      "dw_idx9": MLFeatureValue(multiArray: try array(args, "dw_idx9", [1, l * 9], int: true)),
      "cf_mask": MLFeatureValue(multiArray: try array(args, "cf_mask", [1, 8, l, l])),
      "dec_vis_mask": MLFeatureValue(multiArray: try array(args, "dec_vis_mask", [1, 1, 1, l])),
      "bos_mask": MLFeatureValue(multiArray: try array(args, "bos_mask", [1, 1, 1, l + 1])),
      "cos_vis": MLFeatureValue(multiArray: try array(args, "cos_vis", [1, l, 32])),
      "sin_vis": MLFeatureValue(multiArray: try array(args, "sin_vis", [1, l, 32])),
    ]
    let output = try autoreleasepool { try prefill.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs)) }
    kCache = output.featureValue(for: "k_cache")?.multiArrayValue
    vCache = output.featureValue(for: "v_cache")?.multiArrayValue
    return try argmax(output)
  }

  private func decodeStep(_ args: [String: Any]) throws -> Int {
    guard let decode, let kCache, let vCache else { throw Failure("not_loaded") }
    guard let token = args["token"] as? Int, let slotIndex = args["slot"] as? Int,
          let mask = args["mask"] as? FlutterStandardTypedData else { throw Failure("args") }
    let c = 256
    let bias = try MLMultiArray(shape: [1, 1, 1, c] as [NSNumber], dataType: .float32)
    let slot = try MLMultiArray(shape: [1, 1, c, 1] as [NSNumber], dataType: .float32)
    let biasData = bias.dataPointer.assumingMemoryBound(to: Float.self)
    let slotData = slot.dataPointer.assumingMemoryBound(to: Float.self)
    mask.data.withUnsafeBytes { bytes in
      let values = bytes.bindMemory(to: Float.self)
      for i in 0..<c { biasData[i] = values[i] > 0 ? 0 : -10000; slotData[i] = i == slotIndex ? 1 : 0 }
    }
    let inputs: [String: MLFeatureValue] = [
      "input_ids": MLFeatureValue(multiArray: try scalar(token, shape: [1, 1])),
      "cos_step": MLFeatureValue(multiArray: try array(args, "cos", [1, 1, 32])),
      "sin_step": MLFeatureValue(multiArray: try array(args, "sin", [1, 1, 32])),
      "attn_bias": MLFeatureValue(multiArray: bias),
      "slot": MLFeatureValue(multiArray: slot),
      "k_cache": MLFeatureValue(multiArray: kCache),
      "v_cache": MLFeatureValue(multiArray: vCache),
    ]
    let output = try autoreleasepool { try decode.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs)) }
    self.kCache = output.featureValue(for: "k_cache_out")?.multiArrayValue
    self.vCache = output.featureValue(for: "v_cache_out")?.multiArrayValue
    return try argmax(output)
  }
}
