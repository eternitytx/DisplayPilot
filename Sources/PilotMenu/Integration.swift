import AppKit
import ApplicationServices
import Foundation

enum Local {
  static let config = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/Application Support/DisplayPilot")
  static let log = config.appendingPathComponent("DisplayPilot.log")
  static let agent = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
    "Library/LaunchAgents/com.local.displaypilot.plist")
  static func record(_ message: String) {
    do {
      try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
      let fd = open(log.path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
      guard fd >= 0 else { return }
      let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
      try file.write(
        contentsOf: Data("\(ISO8601DateFormatter().string(from:Date())) \(message)\n".utf8))
      try file.close()
    } catch { NSLog("DisplayPilot log: %@", error.localizedDescription) }
  }
  static func login(_ on: Bool) throws {
    if on {
      try FileManager.default.createDirectory(
        at: agent.deletingLastPathComponent(), withIntermediateDirectories: true)
      let spec: [String: Any] = [
        "Label": "com.local.displaypilot", "RunAtLoad": true, "LimitLoadToSessionType": "Aqua",
        "ProgramArguments": ["/usr/bin/open", Bundle.main.bundlePath],
      ]
      try PropertyListSerialization.data(fromPropertyList: spec, format: .xml, options: 0).write(
        to: agent, options: .atomic)
    } else if FileManager.default.fileExists(atPath: agent.path) {
      try FileManager.default.removeItem(at: agent)
    }
  }
}

// The tap runs on the main run loop. Only a handled brightness gesture is consumed.
final class BrightnessKeys {
  var target: ((CGPoint, Int) -> Bool)?
  private var port: CFMachPort?
  private var source: CFRunLoopSource?
  private var consumed = Set<Int>()
  var active: Bool { port != nil }
  func stop() {
    if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
    if let port { CFMachPortInvalidate(port) }
    port = nil
    source = nil
    consumed.removeAll()
  }
  func start() -> Bool {
    if active { return true }
    guard AXIsProcessTrusted() else { return false }
    let system = UInt32(NSEvent.EventType.systemDefined.rawValue)
    let mask =
      (CGEventMask(1) << system) | (1 << CGEventType.keyDown.rawValue)
      | (1 << CGEventType.keyUp.rawValue)
    let callback: CGEventTapCallBack = { _, type, event, ctx in
      let owner = Unmanaged<BrightnessKeys>.fromOpaque(ctx!).takeUnretainedValue()
      if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let port = owner.port { CGEvent.tapEnable(tap: port, enable: true) }
        owner.consumed.removeAll()
      } else if owner.handle(type, event) {
        return nil
      }
      return Unmanaged.passUnretained(event)
    }
    guard
      let tap = CGEvent.tapCreate(
        tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: mask, callback: callback,
        userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return false }
    port = tap
    source = CFMachPortCreateRunLoopSource(nil, tap, 0)
    CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    return true
  }
  private func handle(_ type: CGEventType, _ ev: CGEvent) -> Bool {
    let code: Int
    let down: Bool
    let delta: Int
    if type.rawValue == NSEvent.EventType.systemDefined.rawValue {
      guard let n = NSEvent(cgEvent: ev), n.subtype.rawValue == 8 else { return false }
      let k = (n.data1 >> 16) & 0xffff
      let state = (n.data1 >> 8) & 255
      guard (k == 2 || k == 3) && (state == 10 || state == 11) else { return false }
      code = 1000 + k
      down = state == 10
      delta = k == 2 ? 6 : -6
    } else {
      let k = Int(ev.getIntegerValueField(.keyboardEventKeycode))
      guard k == 122 || k == 120 else { return false }
      code = k
      down = type == .keyDown
      delta = k == 120 ? 6 : -6
    }
    if !down { return consumed.remove(code) != nil }
    if !ev.flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift]).isEmpty {
      return false
    }
    guard target?(CGEvent(source: nil)?.location ?? ev.location, delta) == true else {
      return false
    }
    consumed.insert(code)
    return true
  }
}
