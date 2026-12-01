import AppKit
import DisplayPilotCore
import SwiftUI

struct DisplayRow: Identifiable {
  let id: CGDirectDisplayID, path: String, name: String, mode: String, rate: String, cap: Bool?,
    hdr: Bool?,
    level: Int?
  var ktc: Bool { name == "M27P6S" }
  static func read() throws -> ([Self], Bool) {
    let all = (try? Screen.all()) ?? []
    let inventory = try Screen.inventory(devices: all)
    var rows = inventory.compactMap { id, device -> Self? in
      guard let s = device, let m = CGDisplayCopyDisplayMode(id) else { return nil }
      let hdr = try? s.hdr()
      var percent: Int?
      if hdr == false, let (v, maximum) = try? s.getVCP(0x10), maximum > 0, v <= maximum {
        percent = Int((Double(v) * 100 / Double(maximum)).rounded())
      }
      let hz = m.refreshRate > 0 ? String(format: "%.0f Hz", m.refreshRate) : "可变刷新率"
      let mode = "\(m.width)×\(m.height)\(m.pixelWidth>m.width ? " HiDPI" : "")"
      let st = s.edid.capState
      return Self(
        id: id, path: s.path, name: s.edid.name, mode: mode, rate: hz, cap: st, hdr: hdr,
        level: percent)
    }.sorted { ($0.ktc ? 0 : 1, $0.name) < ($1.ktc ? 0 : 1, $1.name) }
    for (id, _) in inventory where !rows.contains(where: { $0.id == id }) {
      guard let mode = CGDisplayCopyDisplayMode(id) else { continue }
      let scale = mode.pixelWidth > mode.width ? " HiDPI" : ""
      rows.append(Self(id: id, path: "", name: "外接显示器 \(id)",
        mode: "\(mode.width)×\(mode.height)\(scale)",
        rate: mode.refreshRate > 0 ? String(format: "%.0f Hz", mode.refreshRate) : "可变刷新率",
        cap: nil, hdr: nil, level: nil))
    }
    return (rows, all.contains { $0.edid.name == "M27P6S" } && !rows.contains { $0.ktc })
  }
}

final class PanelModel: ObservableObject {
  static let shared = PanelModel()
  @Published var rows = [DisplayRow]()
  @Published var levels = [UInt32: Int]()
  @Published var settings = false
  @Published var canRepair = false
  @Published var loaded = false
  struct UndoLevel {
    let path: String
    let name: String
    let value: Int
  }
  @Published var undo = [UInt32: UndoLevel]()
  private var lastChange = [UInt32: TimeInterval]()
  private var revision = 0

  @Published var busy = false
  @Published var notice = ""
  @Published var enabledKeys = UserDefaults.standard.bool(forKey: "brightnessKeys")
  @Published var keyActive = false
  @Published var login = FileManager.default.fileExists(atPath: Local.agent.path)
  let io = DispatchQueue(label: "DisplayPilot.hardware", qos: .userInitiated)
  lazy var tuning = TuningModel(queue:io)
  let keys = BrightnessKeys()
  private var guardEngine: EDIDGuard?
  private var observers = [NSObjectProtocol]()
  private var timer: Timer?
  private var reading = false
  private var pending = [UInt32: (DisplayRow, Int, Bool)]()
  private var writing = Set<UInt32>()
  private var due = [UInt32: TimeInterval]()
  private var lastKTC: UInt32? {
    get { UserDefaults.standard.object(forKey: "lastKTC") as? UInt32 }
    set { UserDefaults.standard.set(newValue, forKey: "lastKTC") }
  }
  func start(panelIsVisible: @escaping () -> Bool) {
    Local.record("菜单栏启动 " + Bundle.main.bundlePath)
    keys.target = { [weak self] point, step in
      guard let self, !self.busy,
        let row = self.rows.first(where: {
          CGDisplayBounds($0.id).contains(point) && CGDisplayIsActive($0.id) != 0
        }),
        row.hdr == false, let level = self.levels[row.id]
      else { return false }
      self.change(row, min(100, max(0, level + step)), hud: true)
      return true
    }
    do {
      guardEngine = EDIDGuard()
      try guardEngine?.start()
    } catch { report("EDID 守护启动失败 · \(error)") }
    observers.append(
      NotificationCenter.default.addObserver(
        forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.refresh() })
    observers.append(
      NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
      ) { [weak self] _ in self?.refresh() })
    // Refresh on open and display events. Only an open panel or active brightness keys need polling.
    timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
      guard let self, self.enabledKeys || panelIsVisible() else { return }
      self.refresh()
    }
    refresh()
  }
  func refresh() {
    keyActive = enabledKeys && keys.start()
    login = FileManager.default.fileExists(atPath: Local.agent.path)
    guard !reading, !busy, writing.isEmpty else { return }
    let generation = revision
    reading = true
    io.async {
      let result = Result { try DisplayRow.read() }
      DispatchQueue.main.async {
        self.reading = false
        if generation != self.revision {
          self.refresh()
          return
        }
        guard !self.busy, self.writing.isEmpty else { return }
        self.loaded = true
        switch result {
        case .success(let (rows, offlineKTC)):
          self.canRepair = offlineKTC && self.lastKTC != nil
          self.undo = self.undo.filter { id, item in
            rows.contains {
              $0.id == id && $0.path == item.path && $0.name == item.name && $0.level != nil
            }
          }
          self.rows = rows
          self.levels = Dictionary(
            uniqueKeysWithValues: rows.compactMap { row in row.level.map { (row.id, $0) } })
          if let id = rows.first(where: { $0.ktc })?.id { self.lastKTC = id }
        case .failure(let error):
          self.canRepair = false
          self.rows = []
          self.levels = [:]
          self.report("读取显示器失败 · \(error)")
        }
      }
    }
  }
  func exportReport() {
    let picker = NSOpenPanel()
    picker.canChooseFiles = false
    picker.canChooseDirectories = true
    picker.allowsMultipleSelection = false
    picker.prompt = "导出到此文件夹"
    picker.message = "报告包含当前生效的 EDID，可能含设备序列号。"
    picker.begin { response in
      guard response == .OK, let folder = picker.url else { return }
      self.job("导出显示报告") {
        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/displaypilot-probe")
        process.arguments = [folder.path]
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw PilotError("探测进程退出码 \(process.terminationStatus)") }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let path = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .newlines)
        DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
      }
    }
  }
  func report(_ s: String) {
    notice = s
    Local.record(s)
  }
  func job(_ title: String, _ action: @escaping () throws -> Void) {
    guard !busy else { return }
    revision += 1
    pending.removeAll()
    busy = true
    notice = title + "…"
    io.async {
      let result = Result { try action() }
      DispatchQueue.main.async {
        self.busy = false
        switch result {
        case .success:
          Local.record(title + "完成")
          self.notice = ""
        case .failure(let e):
          let msg = String(describing: e)
          if msg.contains("HDR unavailable; previous display settings restored") {
            self.report("此模式下 HDR 不可用，已恢复之前的显示设置。")
          } else {
            self.report(title + "失败 · " + msg)
          }
        }
        self.refresh()
      }
    }
  }
  func preset(_ value: String, _ title: String) { job(title) { try Presets.activate(value) } }
  func fix() {
    let last = lastKTC
    job("修复扩展显示") {
      let s = try Screen.ktc()
      guard let id = (try? s.cgID()) ?? last else { throw PilotError("未找到此屏幕的显示 ID") }
      try s.fixIndependent(id)
    }
  }
  func reverse(_ row: DisplayRow) {
    guard let u = undo[row.id], u.path == row.path, u.name == row.name else { return }
    undo.removeValue(forKey: row.id)
    change(row, u.value, remember: false)
  }
  func change(_ row: DisplayRow, _ value: Int, hud: Bool = false, remember: Bool = true) {
    guard !busy, row.hdr == false, row.level != nil else { return }
    guard levels[row.id] != value else { return }
    let now = ProcessInfo.processInfo.systemUptime
    if remember, let old = levels[row.id],
      undo[row.id] == nil || now - (lastChange[row.id] ?? 0) > 1.5
    {
      undo[row.id] = UndoLevel(path: row.path, name: row.name, value: old)
    }
    revision += 1
    lastChange[row.id] = now
    levels[row.id] = value
    pending[row.id] = (row, value, hud)
    if writing.insert(row.id).inserted { schedule(row.id) }
  }
  // Send the newest pending value, with at most one transfer per screen in flight.
  private func schedule(_ id: UInt32) {
    let delay = max(0, (due[id] ?? 0) - ProcessInfo.processInfo.systemUptime)
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
      guard let (row, v, hud) = self.pending.removeValue(forKey: id), !self.busy else {
        self.writing.remove(id)
        return
      }
      self.due[id] = ProcessInfo.processInfo.systemUptime + 0.1
      self.io.async {
        let result = Result {
          guard
            let s = try Screen.all().first(where: {
              $0.path == row.path && $0.edid.name == row.name && (try? $0.cgID()) == id
            })
          else { throw PilotError("显示器已断开") }
          try s.brightness(v)
          if hud {
            DispatchQueue.main.async {
              do { try s.showBrightnessHUD(v) } catch { self.report("HUD · \(error)") }
            }
          }
        }
        DispatchQueue.main.async {
          if case .failure(let e) = result {
            self.pending[id] = nil
            self.writing.remove(id)
            self.report("亮度调节失败 · \(e)")
            self.refresh()
            return
          }
          if self.pending[id] != nil { self.schedule(id) } else { self.writing.remove(id) }
        }
      }
    }
  }
  func keySwitch(_ on: Bool) {
    UserDefaults.standard.set(on, forKey: "brightnessKeys")
    enabledKeys = on
    if !on { keys.stop() }
    keyActive = on && keys.start()
    Local.record("亮度键 enabled=\(on) active=\(keyActive)")
  }
  func authorize() {
    let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
    _ = AXIsProcessTrustedWithOptions(options)
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }
  func loginSwitch(_ on: Bool) {
    do {
      try Local.login(on)
      login = on
      Local.record("登录自启 \(on)")
    } catch { report("登录自启设置失败 · \(error)") }
  }
}
