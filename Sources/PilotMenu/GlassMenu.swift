import AppKit
import SwiftUI

private final class MenuWindow: NSPanel {
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@MainActor
final class GlassMenu: NSObject, NSApplicationDelegate {
  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  private let panel = MenuWindow(
    contentRect: NSRect(x: 0, y: 0, width: 356, height: 300),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  private var globalMonitor: Any?
  private var localMonitor: Any?
  private var size = NSSize(width: 356, height: 300)

  func applicationDidFinishLaunching(_ notification: Notification) {
    PanelModel.shared.start { [weak panel] in panel?.isVisible == true }
    if let button = item.button {
      button.image = NSImage(
        systemSymbolName: "display.2", accessibilityDescription: "DisplayPilot")
      button.setAccessibilityLabel("DisplayPilot")
      button.toolTip = "DisplayPilot"
      button.target = self
      button.action = #selector(toggle)
    }
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .popUpMenu
    panel.isMovable = false
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
    panel.title = "DisplayPilot"
    panel.animationBehavior = .none

    // The clear, borderless window contributes no surface. The root glass view
    // alone supplies the panel material and silhouette behind the SwiftUI controls.
    let host = NSHostingView(
      rootView: Panel(model: .shared)
        .fixedSize(horizontal: true, vertical: true)
        .onGeometryChange(for: CGSize.self) {
          $0.size
        } action: { [weak self] value in
          DispatchQueue.main.async { self?.resize(value) }
        })
    host.sizingOptions = [.intrinsicContentSize]
    let root: NSView
    let radius: CGFloat = 22
    if #available(macOS 26, *) {
      let glass = NSGlassEffectView()
      glass.style = .regular
      glass.cornerRadius = radius
      glass.contentView = host
      root = glass
    } else {
      let backdrop = NSVisualEffectView()
      backdrop.material = .popover
      backdrop.blendingMode = .behindWindow
      backdrop.state = .active
      host.frame = backdrop.bounds
      host.autoresizingMask = [.width, .height]
      backdrop.addSubview(host)
      root = backdrop
    }
    root.wantsLayer = true
    root.layer?.cornerRadius = radius
    root.layer?.masksToBounds = true
    panel.contentView = root
    resize(host.fittingSize)

    globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
      .leftMouseDown, .rightMouseDown, .otherMouseDown,
    ]) { [weak self] _ in
      self?.panel.orderOut(nil)
    }
    localMonitor = NSEvent.addLocalMonitorForEvents(matching: [
      .leftMouseDown, .rightMouseDown, .keyDown,
    ]) { [weak self] event in
      guard let self, self.panel.isVisible else { return event }
      if event.type == .keyDown, event.keyCode == 53, event.window === self.panel {
        self.panel.orderOut(nil)
        return nil
      }
      if event.type != .keyDown, event.window !== self.panel,
        event.window !== self.item.button?.window,
        !(event.window?.level.rawValue ?? 0 >= NSWindow.Level.popUpMenu.rawValue)
      {
        self.panel.orderOut(nil)
      }
      return event
    }
  }

  private func resize(_ newSize: CGSize) {
    guard newSize.width > 0, newSize.height > 0 else { return }
    let rounded = CGSize(width: ceil(newSize.width), height: ceil(newSize.height))
    guard rounded != size else { return }
    size = rounded
    if panel.isVisible { position() }
  }

  private func position() {
    guard let button = item.button, let anchor = button.window else { return }
    let rect = anchor.convertToScreen(button.convert(button.bounds, to: nil))
    let screen = NSScreen.screens.first { $0.frame.intersects(rect) } ?? anchor.screen
    let bounds = screen?.visibleFrame ?? rect
    let x = min(max(bounds.minX + 4, rect.midX - size.width / 2), bounds.maxX - size.width - 4)
    panel.setFrame(
      NSRect(
        x: x.rounded(), y: (rect.minY - size.height - 4).rounded(), width: size.width,
        height: size.height), display: true)
  }

  @objc private func toggle() {
    if panel.isVisible {
      panel.orderOut(nil)
      return
    }
    PanelModel.shared.refresh()
    position()
    panel.makeKeyAndOrderFront(nil)
  }
  func applicationShouldHandleReopen(_ sender:NSApplication, hasVisibleWindows flag:Bool)->Bool {
    if !panel.isVisible {toggle()}
    return false
  }
  func applicationWillTerminate(_ notification: Notification) {
    if let globalMonitor { NSEvent.removeMonitor(globalMonitor) }
    if let localMonitor { NSEvent.removeMonitor(localMonitor) }
  }
}
