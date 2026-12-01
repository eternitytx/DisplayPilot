import CoreGraphics
import Foundation
import IOKit

typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
typealias CopyEDID =
  @convention(c) (CFTypeRef, UnsafeMutablePointer<Unmanaged<CFData>?>) -> IOReturn
typealias Virtual = @convention(c) (CFTypeRef, UInt32, CFData?) -> IOReturn
let io = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW | RTLD_LOCAL)
func load<T>(_ handle: UnsafeMutableRawPointer?, _ name: String, _: T.Type) throws -> T {
  guard let handle, let p = dlsym(handle, name) else { throw PilotError("missing symbol: \(name)") }
  return unsafeBitCast(p, to: T.self)
}
public struct Screen {
  let av: CFTypeRef
  public let path: String
  public let edid: EDID
  public static func all() throws -> [Screen] {
    let create = try load(io, "IOAVServiceCreateWithService", Create.self)
    let copy = try load(io, "IOAVServiceCopyEDID", CopyEDID.self)
    var iter: io_iterator_t = 0
    guard
      IOServiceGetMatchingServices(
        kIOMainPortDefault, IOServiceMatching("DCPAVServiceProxy"), &iter) == 0
    else { throw PilotError("enumeration failed") }
    defer { IOObjectRelease(iter) }
    var screens = [Screen]()
    while case let n = IOIteratorNext(iter), n != 0 {
      defer { IOObjectRelease(n) }
      guard
        IORegistryEntryCreateCFProperty(n, "Location" as CFString, nil, 0)?.takeRetainedValue()
          as? String == "External",
        let av = create(nil, n)?.takeRetainedValue()
      else { continue }
      var data: Unmanaged<CFData>?
      var path = [CChar](repeating: 0, count: 4096)
      guard copy(av, &data) == 0, let bytes = data?.takeRetainedValue(),
        IORegistryEntryGetPath(n, kIOServicePlane, &path) == 0
      else { continue }
      let registryPath = String(cString: path)
      do {
        screens.append(Screen(av: av, path: registryPath, edid: try EDID(bytes as Data)))
      } catch {
        FileHandle.standardError.write(Data("Skipping invalid EDID at \(registryPath): \(error)\n".utf8))
      }
    }
    return screens
  }
  /// CoreGraphics also reports displays without an Apple Silicon AV service.
  public static func inventory() throws -> [(id: CGDirectDisplayID, device: Screen?)] {
    return try inventory(devices: (try? all()) ?? [])
  }
  public static func inventory(devices: [Screen]) throws -> [(id: CGDirectDisplayID, device: Screen?)] {
    let outputs = try externalDisplayIDs().map { id in
      OutputIdentity(id: id, vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                     serial: CGDisplaySerialNumber(id))
    }
    return pair(devices: devices, outputs: outputs)
  }

  struct OutputIdentity {
    let id: CGDirectDisplayID
    let vendor, model, serial: UInt32
  }

  private var serial: UInt32 {
    edid.data[12..<16].reversed().reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
  }

  static func pair(devices: [Screen], outputs: [OutputIdentity]) -> [(id: CGDirectDisplayID, device: Screen?)] {
    outputs.map { output in
      let services = devices.filter { $0.edid.vendor == output.vendor && $0.edid.product == output.model }
      let peers = outputs.filter { $0.vendor == output.vendor && $0.model == output.model }
      if peers.count == 1, services.count == 1, let device = services.first,
         output.serial == 0 || device.serial == 0 || output.serial == device.serial {
        return (output.id, device)
      }
      guard output.serial != 0, peers.filter({ $0.serial == output.serial }).count == 1 else {
        return (output.id, nil)
      }
      let matching = services.filter { $0.serial == output.serial }
      return (output.id, matching.count == 1 ? matching[0] : nil)
    }
  }

  /// Select an AV service by its complete EDID name or registry path.
  public static func matching(_ selector: String, in devices: [Screen]) throws -> Screen {
    let matches = devices.filter { $0.path == selector || $0.edid.name == selector }
    guard !selector.isEmpty, matches.count == 1 else {
      throw PilotError("expected one external display matching '\(selector)', found \(matches.count); use its exact registry path if names repeat")
    }
    return matches[0]
  }

  public static func ktc() throws -> Screen {
    let matches = try all().filter {
      $0.edid.name == "M27P6S" && $0.edid.vendor == 0x4d67 && $0.edid.product == 0x27ae
    }
    guard matches.count == 1 else {
      throw PilotError("expected one M27P6S, found \(matches.count)")
    }
    return matches[0]
  }
  public func configure(_ target: EDID?) throws {
    if let target {
      guard target.matchesIdentity(of: edid) else {
        throw PilotError("target identity mismatch")
      }
      if target.hash == edid.hash {
        print("already effective")
        return
      }
    }
    let set = try load(io, "IOAVServiceSetVirtualEDIDMode", Virtual.self)
    let kr = set(av, target == nil ? 0 : 1, target.map { $0.data as CFData })
    guard kr == 0 else {
      throw PilotError(String(format: "SetVirtualEDIDMode IOReturn=0x%08x", kr))
    }
    for _ in 0..<24 {
      Thread.sleep(forTimeInterval: 0.5)
      guard let current = try? Self.ktc(), current.path == path else { continue }
      let digest = current.edid.hash
      if target.map({ $0.hash == digest }) ?? current.edid.confirmsFactoryRestore(from: edid) {
        print("verified readback sha256=\(digest)")
        return
      }
    }
    throw PilotError("override call returned success but expected EDID readback timed out")
  }
  static func onlineIDs() throws -> [CGDirectDisplayID] {
    var ids = [CGDirectDisplayID](repeating: 0, count: 32)
    var n: UInt32 = 0
    guard CGGetOnlineDisplayList(32, &ids, &n) == .success else {
      throw PilotError("online list failed")
    }
    return Array(ids.prefix(Int(n)))
  }
  public static func externalDisplayIDs() throws -> [CGDirectDisplayID] {
    try onlineIDs().filter { CGDisplayIsBuiltin($0) == 0 }
  }
  public func cgID() throws -> CGDirectDisplayID {
    let pairs = try Self.inventory(devices: Self.all())
    guard let match = pairs.first(where: {
      $0.device?.path == path && $0.device?.edid.matchesIdentity(of: edid) == true
    }) else {
      throw PilotError("ambiguous/offline CG display for \(edid.name)")
    }
    return match.id
  }
  public func modes() throws -> [CGDisplayMode] {
    let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
    return CGDisplayCopyAllDisplayModes(try cgID(), options) as? [CGDisplayMode] ?? []
  }
  public func select(_ hz: Double, width: Int? = nil, hidpi: Bool? = nil) throws {
    let id = try cgID()
    guard let old = CGDisplayCopyDisplayMode(id) else { throw PilotError("no active mode") }
    let candidates = try modes().filter {
      abs($0.refreshRate - hz) < 0.6 && (width == nil || $0.width == width)
        && (hidpi == nil || ($0.pixelWidth > $0.width) == hidpi)
    }
    func rank(_ m: CGDisplayMode) -> Int {
      if m.width == old.width && m.pixelWidth == old.pixelWidth { return 0 }
      if m.width == 3840 && m.pixelWidth == 3840 { return 1 }
      return 2 + abs(m.width - old.width)
    }
    guard let mode = candidates.min(by: { rank($0) < rank($1) }) else {
      throw PilotError("no matching \(hz) Hz mode")
    }
    try commit(id, mode)
  }
  func commit(_ id: CGDirectDisplayID, _ mode: CGDisplayMode) throws {
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success else {
      throw PilotError("begin configuration failed")
    }
    guard CGConfigureDisplayWithDisplayMode(config, id, mode, nil) == .success else {
      CGCancelDisplayConfiguration(config)
      throw PilotError("configure mode failed")
    }
    let status = CGCompleteDisplayConfiguration(config, .forSession)
    guard status == .success else { throw PilotError("mode commit rejected: \(status.rawValue)") }
    for _ in 0..<10 {
      Thread.sleep(forTimeInterval: 0.3)
      if CGDisplayCopyDisplayMode(id)?.ioDisplayModeID == mode.ioDisplayModeID { break }
    }
    guard CGDisplayCopyDisplayMode(id)?.ioDisplayModeID == mode.ioDisplayModeID else {
      throw PilotError("requested mode did not become active")
    }
    print("requested", Self.describe(mode))
  }
  public static func describe(_ m: CGDisplayMode) -> String {
    String(
      format: "%dx%d buffer=%dx%d %.3fHz mode=%d", m.width, m.height, m.pixelWidth, m.pixelHeight,
      m.refreshRate, m.ioDisplayModeID)
  }
}
