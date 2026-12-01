import CoreGraphics
import DisplayPilotCore
import Foundation

var args = Array(CommandLine.arguments.dropFirst())
func file(_ arg: String) throws -> EDID { try EDID(Data(contentsOf: URL(fileURLWithPath: arg))) }
do {
  var displaySelector: String?
  if let i = args.firstIndex(of: "--match") {
    guard i + 1 < args.count, !args[i + 1].isEmpty, !args[i + 1].hasPrefix("--") else {
      throw PilotError("--match requires a display name or path")
    }
    displaySelector = args[i + 1]
    args.removeSubrange(i...i + 1)
    let selectable = ["dump", "modes", "brightness", "hud", "ddc-scan"]
    guard selectable.contains(args.first ?? "") || displaySelector == "M27P6S" else {
      throw PilotError("this command supports M27P6S only")
    }
  }
  if let i = args.firstIndex(of: "--max-hz") {
    guard args.first == "patch", i + 1 < args.count, args[i + 1] == "144" else {
      throw PilotError("supported cap is 144 Hz")
    }
    args.removeSubrange(i...i + 1)
  }
  if let op = args.first, ["dump", "patch", "apply"].contains(op),
    let i = args.firstIndex(of: op == "apply" ? "--edid" : "--out"), i == args.count - 2
  {
    args.remove(at: i)
  }
  func selectedTarget() throws -> Screen {
    if let displaySelector { return try Screen.matching(displaySelector, in: Screen.all()) }
    return try Screen.ktc()
  }
  switch (args.first, args.count) {
  case ("list", 1):
    let devices = (try? Screen.all()) ?? []
    let inventory = try Screen.inventory(devices: devices)
    for (id, device) in inventory {
      guard let s = device else {
        print("Display id=\(id)", CGDisplayCopyDisplayMode(id).map(Screen.describe) ?? "no-mode",
              "hardware-controls=unavailable")
        continue
      }
      let state =
        s.edid.capState.map { $0 ? "capped-bytes" : "factory-bytes" } ?? "other"
      print(
        s.edid.name, "id=\(id)", "HDR=\((try? s.hdr()).map(String.init) ?? "unknown")", state,
        "path=\(s.path)", "sha256=" + s.edid.hash, "active=\(CGDisplayIsActive(id))",
        CGDisplayCopyDisplayMode(id).map(Screen.describe) ?? "no-mode")
    }
    let pairedPaths = Set(inventory.compactMap { $0.device?.path })
    for device in devices where !pairedPaths.contains(device.path) {
      print(device.edid.name, "path=\(device.path)", "CoreGraphics-id=unresolved")
    }
  case ("modes", 1): for m in try selectedTarget().modes() { print(Screen.describe(m)) }
  case ("dump", 2):
    try selectedTarget().edid.data.write(
      to: URL(fileURLWithPath: args[1]), options: .withoutOverwriting)
  case ("inspect", 2): print(try file(args[1]).summary())
  case ("filter-displayid", 5), ("filter-timings", 5):
    guard let hz = Double(args[2]), let mhz = Double(args[3]) else {
      throw PilotError("usage: \(args[0]) INPUT MAX_HZ MAX_MHZ OUTPUT")
    }
    let source = try file(args[1])
    let (candidate, offsets) = try args[0] == "filter-timings"
      ? source.filteringDisplayTimings(maxHz: hz, maxMHz: mhz)
      : source.filteringDetailedTimings(maxHz: hz, maxMHz: mhz)
    try candidate.data.write(to: URL(fileURLWithPath: args[4]), options: .withoutOverwriting)
    print("Removed detailed timings at", offsets.map { String(format: "0x%04x", $0) }.joined(separator: ", "))
    print("Offline candidate. Other advertised modes require review; pipe allocation is unverified.")
  case ("candidate", 4):
    let input = URL(fileURLWithPath: args[2])
    let report = try Data(contentsOf: URL(fileURLWithPath: args[1]))
    let result = try file(args[2]).candidate(from: report, filename: input.lastPathComponent)
    try result.edid.data.write(to: URL(fileURLWithPath: args[3]), options: .withoutOverwriting)
    print(String(format: "Offline candidate: %.3f Hz, %.3f MHz; removed %d detailed timings.",
                 result.hz, result.mhz, result.removed.count))
  case ("patch", 3):
    try file(args[1]).cap144().data.write(
      to: URL(fileURLWithPath: args[2]), options: .withoutOverwriting)
  case ("apply", 2):
    try GuardPolicy.transaction {
      try Screen.ktc().configure(file(args[1]))
      try GuardPolicy.paused(false)
    }
  case ("reset", 1):
    try GuardPolicy.transaction {
      try GuardPolicy.paused(true)
      try Screen.ktc().configure(nil)
    }
  case ("preset", 2): try Presets.activate(args[1])
  case ("daemon", 2): try EDIDGuard(file(args[1])).run()
  case ("picture", 3), ("picture", 4):
    let screen = try Screen.matching(args[1], in: Screen.all())
    let keys: [String: PictureControl] = [
      "contrast": .contrast, "red": .red, "green": .green, "blue": .blue,
    ]
    guard let control = keys[args[2]] else {
      throw PilotError("expected one display name and contrast|red|green|blue")
    }
    let value: PictureValue
    if args.count == 4 {
      guard let n = Int(args[3]) else { throw PilotError("expected hardware value") }
      value = try screen.setPicture(control, raw: n)
    } else {
      value = try screen.picture(control)
    }
    print(value.current, value.maximum)
  case ("brightness", 1): print(try selectedTarget().getVCP(0x10))
  case ("brightness", 2):
    guard let v = Int(args[1]) else { throw PilotError("expected percentage") }
    try selectedTarget().brightness(v)
  case ("hud", 2):
    guard let v = Int(args[1]) else { throw PilotError("expected percentage") }
    try selectedTarget().showBrightnessHUD(v)
    RunLoop.current.run(until: Date().addingTimeInterval(0.5))
  case ("ddc-scan", 1), ("ddc-scan", 2):
    let codes: [UInt8]
    if args.count == 2 {
      guard let code = UInt8(args[1], radix: 16) else { throw PilotError("expected hex VCP code") }
      codes = [code]
    } else {
      codes = Array(UInt8.min...UInt8.max)
    }
    let target = try selectedTarget()
    for code in codes {
      do { print(String(format: "%02x", code), try target.getVCP(code)) } catch {
        print(String(format: "%02x", code), error)
      }
    }
  case ("fix-independent", 1), ("fix-independent", 2):
    let s = try Screen.ktc()
    if args.count == 2 {
      guard let id = UInt32(args[1]) else { throw PilotError("expected display ID") }
      try s.fixIndependent(id)
    } else {
      try s.fixIndependent(s.cgID())
    }
  case ("hz", 2), ("hz", 3):
    guard let hz = Double(args[1]), [60, 120, 144, 160].contains(hz) else {
      throw PilotError("unsupported refresh")
    }
    if args.count == 3 {
      guard let w = Int(args[2]), w > 0 else { throw PilotError("expected HiDPI width") }
      try Screen.ktc().select(hz, width: w, hidpi: true)
    } else {
      try Screen.ktc().select(hz)
    }
  default:
    throw PilotError(
      "list | modes [--match NAME_OR_PATH] | dump [--match NAME_OR_PATH] FILE | inspect FILE | filter-displayid/filter-timings IN MAX_HZ MAX_MHZ OUT | candidate REPORT_JSON EFFECTIVE_BIN OUT | patch IN OUT | apply FILE | reset | hz 60|120|144|160 | preset cap144|native160|solo | picture DISPLAY contrast|red|green|blue [VALUE] | daemon EDID | brightness [--match NAME_OR_PATH] [0-100] | ddc-scan [--match NAME_OR_PATH] [hex] | hud [--match NAME_OR_PATH] PERCENT | fix-independent [id]"
    )
  }
} catch {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
