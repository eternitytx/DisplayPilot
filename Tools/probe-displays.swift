#!/usr/bin/swift
import Foundation
import CryptoKit
import IOKit
#if canImport(DisplayPilotCore)
import DisplayPilotCore

func exportCandidate(report: Data, directory: URL, index: Int) -> String {
    let source = "effective-\(index).bin"
    let filename = "candidate-\(index).bin"
    do {
        let bytes = try Data(contentsOf: directory.appendingPathComponent(source))
        let result = try EDID(bytes).candidate(from: report, filename: source)
        try result.edid.data.write(to: directory.appendingPathComponent(filename), options: .withoutOverwriting)
        return String(format: "离线候选：%@（%.3f Hz，%.3f MHz）。需实屏验证。", filename, result.hz, result.mhz)
    } catch let error as PilotError {
        return "未生成候选：" + error.description
    } catch {
        // I/O error descriptions can contain the user's home directory.
        return "未生成候选：无法读写导出文件或解析报告。"
    }
}
#endif

// Apple Silicon / macOS. Usage: swift probe-displays.swift [output-parent]
func visit(_ type: String, _ body: (io_service_t, String) throws -> Void) throws {
    var iterator: io_iterator_t = 0
    let status = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(type), &iterator)
    guard status == 0 else { throw NSError(domain: "IOKit", code: Int(status)) }
    defer { IOObjectRelease(iterator) }
    while case let node = IOIteratorNext(iterator), node != 0 {
        defer { IOObjectRelease(node) }
        var path = [CChar](repeating: 0, count: 4096)
        guard IORegistryEntryGetPath(node, kIOServicePlane, &path) == 0 else { continue }
        try body(node, String(cString: path))
    }
}
func property(_ node: io_service_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(node, key as CFString, nil, 0)?.takeRetainedValue()
}
func controller(_ path: String) -> String? {
    for node in path.split(separator: "/") {
        let name = node.prefix { $0 != "@" }
        for prefix in ["dcpext", "dispext"] where name.hasPrefix(prefix) {
            if let index = Int(name.dropFirst(prefix.count)) { return "external-\(index)" }
        }
    }
    return nil
}
func singlePipeCandidate(_ timing: [String: Any], activeID id: Int) -> [String: Any]? {
    guard timing["IsVirtual"] as? Bool == false,
          timing["IsInterlaced"] as? Bool == false,
          timing["HorizontalPipeCount"] as? Int == 1,
          timing["VerticalPipeCount"] as? Int == 1,
          timing["IsSplit"] as? Bool == false,
          let horizontal = timing["HorizontalAttributes"] as? [String: Any],
          let vertical = timing["VerticalAttributes"] as? [String: Any],
          let width = horizontal["Active"] as? Int, width > 0,
          let height = vertical["Active"] as? Int, height > 0,
          let ht = horizontal["Total"] as? Int, ht >= width,
          let vt = vertical["Total"] as? Int, vt >= height,
          let precise = (vertical["PreciseSyncRate"] as? NSNumber)?.doubleValue, precise.isFinite, precise > 0,
          let timingID = timing["ID"] as? Int else { return nil }
    let hz = precise / 65536
    var candidate: [String: Any] = ["width":width, "height":height, "hz":hz,
            "horizontalTotal":ht, "verticalTotal":vt,
            "estimatedPixelMHz":Double(ht) * Double(vt) * hz / 1e6,
            "active":timingID == id, "timingID":timingID]
    // Only join colors explicitly attached to this timing. These are driver codes.
    if let modes = timing["ColorModes"] as? [[String: Any]],
       let unsafe = timing["UnsafeColorElementIDs"] as? [Int] {
        let dscRequired = timing["DSCRequiredColorElementIDs"] as? [Int]
        candidate["driverColorModes"] = modes.compactMap { mode -> [String: Any]? in
            guard let colorID = mode["ID"] as? Int, !unsafe.contains(colorID),
                  mode["IsVirtual"] as? Bool == false else { return nil }
            var color: [String: Any] = ["id": colorID]
            for key in ["Depth", "EOTF", "DynamicRange", "PixelEncoding"] {
                color[key] = mode[key] as? Int
            }
            color["requiresDSC"] = dscRequired?.contains(colorID)
            return color
        }
    }
    return candidate
}
typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
typealias CopyEDID = @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn

let parent = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? FileManager.default.currentDirectoryPath)
let dir = parent.appendingPathComponent("DisplayProbe-" + UUID().uuidString)
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
var displays = [[String: Any]](), timings = [[String: Any]]()
var notes = [String]()
if let lib = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW),
      let a = dlsym(lib, "IOAVServiceCreateWithService"), let b = dlsym(lib, "IOAVServiceCopyEDID")
{
let create = unsafeBitCast(a, to: Create.self), copy = unsafeBitCast(b, to: CopyEDID.self)
try visit("DCPAVServiceProxy") { node, path in
    guard property(node,"Location") as? String == "External" else { return }
    var row: [String: Any] = ["path":path]
    row["controller"] = controller(path)
    defer { displays.append(row) }
    var bytes: Unmanaged<CFData>?
    guard let av = create(nil,node)?.takeRetainedValue(), copy(av,&bytes) == 0,
          let data = bytes?.takeRetainedValue() as Data?, !data.isEmpty
    else { row["status"] = "no readable EDID"; return }
    let file = "effective-\(displays.count+1).bin"
    try data.write(to: dir.appendingPathComponent(file), options: .withoutOverwriting)
    row["file"] = file
    row["bytes"] = data.count
    row["sha256"] = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    guard data.count >= 128 else { row["status"] = "truncated"; return }
    row["vendorID"] = Int(data[8])*256 + Int(data[9])
    row["productID"] = Int(data[11])*256 + Int(data[10])
    for i in stride(from:54, through:108, by:18) where data[i..<i+5].elementsEqual([0,0,0,252,0]) {
        row["name"] = String(decoding:data[i+5..<i+18],as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }
}
} else { notes.append("此系统未提供 IOAVService EDID 读取接口") }
try visit("IOMobileFramebuffer") { node,path in
    guard let id = property(node,"DPTimingModeId") as? Int,
          let entries = property(node,"TimingElements") as? [[String:Any]],
          let mode = entries.first(where:{ $0["ID"] as? Int == id }) else { return }
    var row: [String:Any] = ["path":path,"timingID":id]
    row["controller"] = controller(path)
    let h = mode["HorizontalAttributes"] as? [String:Any], v = mode["VerticalAttributes"] as? [String:Any]
    row["width"] = h?["Active"]; row["height"] = v?["Active"]
    row["hz"] = (v?["PreciseSyncRate"] as? Double).map { $0/65536 }
    for key in ["IsSplit","HorizontalPipeCount","VerticalPipeCount"] { row[key] = mode[key] }
    // Driver-reported candidates, not evidence that a monitor accepted a mode.
    if controller(path) != nil {
        row["singlePipeTimings"] = entries.compactMap { singlePipeCandidate($0, activeID: id) }
    }
    if let key = controller(path) {
        let matches = displays.filter { $0["controller"] as? String == key && $0["file"] != nil }
        if matches.count == 1 { row["edidFile"] = matches[0]["file"] }
    }
    timings.append(row)
}
let report: [String:Any] = ["schemaVersion":2,"captured":ISO8601DateFormatter().string(from:Date()),"system":ProcessInfo.processInfo.operatingSystemVersionString,"displays":displays,"timings":timings,"notes":notes]
let json = try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys])
try json.write(to:dir.appendingPathComponent("report.json"))
var summary = ["DisplayPilot 显示兼容性摘要", ProcessInfo.processInfo.operatingSystemVersionString]
let readable = displays.filter { $0["file"] != nil }
if readable.isEmpty { summary.append("本次未读取到外接显示器 EDID。") }
for (index, screen) in displays.enumerated() where screen["file"] != nil {
    // Do not copy binary serial numbers, registry paths or EDID hashes into the summary.
    let rawName = screen["name"] as? String ?? "外接显示器"
    let name = rawName.components(separatedBy: .controlCharacters).joined()
    summary.append("\n显示器：\(name)")
    #if canImport(DisplayPilotCore)
    summary.append(exportCandidate(report: json, directory: dir, index: index + 1))
    #endif
    let associated = timings.filter { ($0["edidFile"] as? String) == (screen["file"] as? String) }
    guard associated.count == 1, let current = associated.first,
          let width = current["width"] as? Int, let height = current["height"] as? Int,
          let hz = current["hz"] as? Double else {
        summary.append("未能唯一对应当前物理时序。")
        continue
    }
    summary.append(String(format: "当前输出：%d × %d，%.3f Hz", width, height, hz))
    if let hp = current["HorizontalPipeCount"] as? Int, let vp = current["VerticalPipeCount"] as? Int,
       let split = current["IsSplit"] as? Bool {
        summary.append("驱动管线：\(hp) × \(vp)，拆分：\(split ? "是" : "否")")
    }
    else { summary.append("驱动未完整报告当前管线数量或拆分状态。") }
    let modes = current["singlePipeTimings"] as? [[String: Any]] ?? []
    let rates = Set(modes.compactMap { mode -> String? in
        guard mode["width"] as? Int == width, mode["height"] as? Int == height,
              let f = mode["hz"] as? Double else { return nil }
        return String(format: "%.3f", f)
    }).sorted { (Double($0) ?? 0) < (Double($1) ?? 0) }
    if rates.isEmpty {
        summary.append("当前分辨率未取得可确认的单管线逐行时序。")
    } else {
        summary.append("同分辨率下驱动列为单管线的逐行时序（Hz）：" + rates.joined(separator: "、"))
        summary.append("这些刷新率的 HDR 可用性和实际输出色深仍需逐一验证。")
    }
}
try summary.joined(separator: "\n").write(to: dir.appendingPathComponent("summary.txt"), atomically:true, encoding:.utf8)
print(dir.path)
