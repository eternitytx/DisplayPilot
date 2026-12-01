import CoreGraphics
import Foundation
import IOKit
import ObjectiveC

let coreDisplay = dlopen(
  "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay", RTLD_LOCAL | RTLD_NOW)
typealias Flag = @convention(c) (UInt32) -> Bool
typealias SetFlag = @convention(c) (UInt32, Bool) -> Void
typealias I2C =
  @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

public enum PictureControl: UInt8, CaseIterable {
  case contrast = 0x12
  case red = 0x16
  case green = 0x18
  case blue = 0x1a
  public var label: String {
    switch self {
    case .contrast: return "对比度"
    case .red: return "红增益"
    case .green: return "绿增益"
    case .blue: return "蓝增益"
    }
  }
}
public struct PictureValue {
  public let current: Int, maximum: Int
}
extension Screen {
  public func picture(_ control: PictureControl) throws -> PictureValue {
    let (v, max) = try getVCP(control.rawValue)
    guard max > 0, (0...max).contains(v) else { throw PilotError("显示器返回了无效范围") }
    return PictureValue(current: v, maximum: max)
  }
  @discardableResult public func setPicture(_ control: PictureControl, raw: Int) throws
    -> PictureValue
  {
    let before = try picture(control)
    guard (0...before.maximum).contains(raw) else { throw PilotError("数值超出显示器范围") }
    if before.current == raw { return before }
    try sendDDC([3, control.rawValue, UInt8(raw >> 8), UInt8(raw & 255)])
    for _ in 0..<3 {
      usleep(100000)
      if let now = try? picture(control), now.current == raw { return now }
    }
    throw PilotError("\(control.label)未得到显示器确认，当前图像模式可能锁定了调节")
  }
  public func hdr() throws -> Bool {
    try load(coreDisplay, "CoreDisplay_Display_IsHDRModeEnabled", Flag.self)(cgID())
  }
  public func setHDR(_ on: Bool) throws {
    let id = try cgID()
    if try hdr() == on { return }
    guard
      !on || (try? load(coreDisplay, "CoreDisplay_Display_SupportsHDRMode", Flag.self)(id)) == true
    else { throw PilotError("HDR unavailable") }
    try load(coreDisplay, "CoreDisplay_Display_SetHDRModeEnabled", SetFlag.self)(id, on)
    for _ in 0..<16 {
      Thread.sleep(forTimeInterval: 0.25)
      if try hdr() == on { return }
    }
    throw PilotError("HDR readback mismatch")
  }
  // No public/raw I2C entry point. SetVCP is restricted to brightness and the four typed picture controls.
  private func sendDDC(_ payload: [UInt8]) throws {
    let write = try load(io, "IOAVServiceWriteI2C", I2C.self)
    var frame = [UInt8(0x80 | payload.count)] + payload
    frame.append(frame.reduce(0x6e ^ 0x51, ^))
    let rc = frame.withUnsafeMutableBytes {
      write(av, 0x37, 0x51, $0.baseAddress!, UInt32($0.count))
    }
    guard rc == 0 else { throw PilotError(String(format: "DDC request error %08x", rc)) }
  }
  public func getVCP(_ code: UInt8) throws -> (Int, Int) {
    let read = try load(io, "IOAVServiceReadI2C", I2C.self)
    for wait in [50000, 100000, 150000] {
      try sendDDC([1, code])
      usleep(useconds_t(wait))
      var b = [UInt8](repeating: 0, count: 11)
      let rc = b.withUnsafeMutableBytes { read(av, 0x37, 0, $0.baseAddress!, UInt32($0.count)) }
      guard rc == 0, b.starts(with: [0x6e, 0x88, 2]), b[4] == code, b.reduce(0x50, ^) == 0 else {
        continue
      }
      guard b[3] == 0 else { throw PilotError("unsupported VCP") }
      return (Int(b[8]) * 256 + Int(b[9]), Int(b[6]) * 256 + Int(b[7]))
    }
    throw PilotError("no valid VCP reply")
  }
  public func brightness(_ percent: Int) throws {
    guard (0...100).contains(percent), try !hdr() else {
      throw PilotError("brightness requires SDR and 0...100")
    }
    let (_, max) = try getVCP(0x10)
    guard max > 0 else { throw PilotError("invalid brightness range") }
    let raw = (percent * max + 50) / 100
    try sendDDC([3, 0x10, UInt8(raw >> 8), UInt8(raw & 255)])
    usleep(100000)
    guard try getVCP(0x10).0 == raw else { throw PilotError("brightness readback mismatch") }
  }
  public func showBrightnessHUD(_ percent: Int) throws {
    guard (0...100).contains(percent),
      dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY | RTLD_LOCAL) != nil,
      let cls = NSClassFromString("OSDManager")
    else { throw PilotError("OSD unavailable") }
    let shared = NSSelectorFromString("sharedManager")
    let show = NSSelectorFromString(
      "showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:")
    guard let getter = class_getClassMethod(cls, shared),
      let method = class_getInstanceMethod(cls, show)
    else { throw PilotError("OSD selector missing") }
    typealias Shared = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>?
    typealias Show =
      @convention(c) (AnyObject, Selector, Int, UInt32, UInt32, UInt32, UInt32, UInt32, Bool) ->
      Void
    guard
      let mgr = unsafeBitCast(method_getImplementation(getter), to: Shared.self)(cls, shared)?
        .takeUnretainedValue()
    else { throw PilotError("OSD manager unavailable") }
    unsafeBitCast(method_getImplementation(method), to: Show.self)(
      mgr, show, 1, try cgID(), 0x1f4, 1000, UInt32(percent), 100, false)
  }
  public func fixIndependent(_ id: UInt32) throws {
    guard CGDisplayIsBuiltin(id) == 0, CGDisplayVendorNumber(id) == edid.vendor,
      CGDisplayModelNumber(id) == edid.product
    else { throw PilotError("display ID does not match KTC") }
    let lib = dlopen(
      "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW | RTLD_LOCAL)
    typealias Fix = @convention(c) (CGDisplayConfigRef?, UInt32, Bool) -> Int32
    let fix = try load(lib, "SLSConfigureDisplayIndependentOutput", Fix.self)
    var cfg: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&cfg) == .success else {
      throw PilotError("configuration failed")
    }
    guard fix(cfg, id, false) == 0 else {
      CGCancelDisplayConfiguration(cfg)
      throw PilotError("repair rejected")
    }
    guard CGCompleteDisplayConfiguration(cfg, .forSession) == .success else {
      throw PilotError("repair commit failed")
    }
  }
}
