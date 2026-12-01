import AppKit
import CoreGraphics
import Foundation

public enum GuardPolicy {
  static let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
    0
  ].appendingPathComponent("DisplayPilot")
  static let pause = dir.appendingPathComponent("guard-paused")
  static let enabled = dir.appendingPathComponent("guard-enabled")
  // Serialize reset/preset/guard writes even when invoked by different processes.
  public static func transaction<T>(_ body: () throws -> T) throws -> T {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fd = open(dir.appendingPathComponent("edid.lock").path, O_CREAT | O_RDWR, 0o600)
    guard fd >= 0 else { throw PilotError("cannot open guard lock") }
    defer { close(fd) }
    guard flock(fd, LOCK_EX) == 0 else { throw PilotError("cannot acquire guard lock") }
    defer { flock(fd, LOCK_UN) }
    return try body()
  }
  static var isPaused: Bool { FileManager.default.fileExists(atPath: pause.path) }
  public static func paused(_ yes: Bool) throws {
    if yes {
      try Data().write(to: pause, options: .atomic)
    } else {
      try Data().write(to: enabled, options: .atomic)
      if FileManager.default.fileExists(atPath: pause.path) { try FileManager.default.removeItem(at: pause) }
    }
  }
}
private struct DisplayPin: Decodable {
  let edid: Data
  let width, height: Int
  let hz: Double
  let hidpi, hdr: Bool
  func restore(on screen: Screen) throws {
    let id = try screen.cgID()
    guard let mode = CGDisplayCopyDisplayMode(id) else { throw PilotError("display mode unavailable") }
    if mode.width != width || mode.height != height || abs(mode.refreshRate - hz) > 0.6
      || (mode.pixelWidth > mode.width) != hidpi {
      try screen.select(hz, width: width, hidpi: hidpi)
    }
    try Screen.ktc().setHDR(hdr)
  }
}
public final class EDIDGuard {
  let fixedTarget: EDID?
  let queue = DispatchQueue(label: "DisplayPilot.EDIDGuard")
  private var lastTopology: Set<CGDirectDisplayID>?
  private var poll: DispatchSourceTimer?
  var pending: DispatchWorkItem?
  var refusedDigest: String?
  var lastDigest: String?
  var appliedAt: TimeInterval?
  public init(_ target: EDID? = nil) { fixedTarget = target }
  func event() {
    queue.async {
      self.pending?.cancel()
      let work = DispatchWorkItem { self.check() }
      self.pending = work
      self.queue.asyncAfter(deadline: .now() + 2, execute: work)
    }
  }
  func check() {
    do {
      try GuardPolicy.transaction {
        guard !FileManager.default.fileExists(atPath: GuardPolicy.pause.path) else { return }
        let file = GuardPolicy.dir.appendingPathComponent("pinned-display.plist")
        guard fixedTarget != nil || FileManager.default.fileExists(atPath: file.path)
          || FileManager.default.fileExists(atPath: GuardPolicy.enabled.path) else { return }
        let online = try Set(Screen.onlineIDs())
        let s = try Screen.ktc()
        if fixedTarget == nil, FileManager.default.fileExists(atPath: file.path) {
          let pin = try PropertyListDecoder().decode(DisplayPin.self, from: Data(contentsOf: file))
          let target = try EDID(pin.edid)
          if target.capState == true, target.matchesIdentity(of: s.edid),
            target.factoryFingerprint == s.edid.factoryFingerprint {
            let changed = online != lastTopology
            let needsEDID = target.hash != s.edid.hash
            if needsEDID { try apply(target, to: s) }
            if changed || needsEDID {
              // Bounded retry after a topology transition; callbacks from our own mode change are ignored.
              lastTopology = online
              for attempt in 0..<3 {
                do { try pin.restore(on: Screen.ktc()); break }
                catch { if attempt == 2 { throw error }; Thread.sleep(forTimeInterval: 0.7) }
              }
            }
            return
          }
        }
        if fixedTarget == nil && s.edid.capState != false { return }
        let target = try fixedTarget ?? s.edid.cap144()
        try apply(target, to: s)
      }
    } catch { print(Date(), "guard:", error) }
  }
  private func apply(_ target: EDID, to s: Screen) throws {
    let digest = target.hash
    guard s.edid.hash != digest, refusedDigest != digest else { return }
    // Latch on failure; only a verified successful apply re-arms normal handling.
    if lastDigest == digest, let appliedAt, ProcessInfo.processInfo.systemUptime - appliedAt < 30 {
      refusedDigest = digest
      throw PilotError("EDID reverted after successful apply; guard suspended until restart")
    }
    refusedDigest = digest
    try s.configure(target)
    appliedAt = ProcessInfo.processInfo.systemUptime
    lastDigest = digest
    refusedDigest = nil
    print(Date(), "guard verified target")
  }
  private var cleanup:(()->Void)?
  public func start() throws {
    guard cleanup == nil else { return }
    let context = Unmanaged.passUnretained(self).toOpaque()
    let callback: CGDisplayReconfigurationCallBack = { _, flags, ctx in
      if !flags.contains(.beginConfigurationFlag), let ctx {
        Unmanaged<EDIDGuard>.fromOpaque(ctx).takeUnretainedValue().event()
      }
    }
    guard CGDisplayRegisterReconfigurationCallback(callback, context) == .success else {
      throw PilotError("callback registration failed")
    }

    let center = NSWorkspace.shared.notificationCenter
    let wake = center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil)
    { [weak self] _ in self?.event() }
    cleanup = { CGDisplayRemoveReconfigurationCallback(callback, context); center.removeObserver(wake) }
    if fixedTarget == nil {
      let timer = DispatchSource.makeTimerSource(queue: queue)
      timer.schedule(deadline: .now() + 15, repeating: 15)
      timer.setEventHandler { [weak self] in self?.event() }
      timer.resume()
      poll = timer
    }
    event()
  }
  deinit { poll?.cancel(); cleanup?() }
  public func run() throws {
    try start()
    RunLoop.main.run()
  }
}
