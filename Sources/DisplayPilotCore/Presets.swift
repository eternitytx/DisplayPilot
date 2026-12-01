import CoreGraphics
import Foundation

public enum Presets {
  public static let cappedHash = "a3c62319da5c29d8cab0cbeccd215abad27462371e9240db4cb2ad3326b16d5f"
  public static func activate(_ name: String) throws {
    guard ["cap144", "native160", "solo"].contains(name) else { throw PilotError("unknown preset") }
    try GuardPolicy.transaction {
      let screen = try Screen.ktc()
      let oldHDR = try screen.hdr()
      guard let oldMode = CGDisplayCopyDisplayMode(try screen.cgID()) else {
        throw PilotError("missing starting mode")
      }
      do {
        let solo = name == "solo"
        if name != "cap144" {
          // Factory-identical bytes can also be supplied by a virtual override.
          try screen.configure(nil)
        } else {
          if screen.edid.capState != true { try screen.configure(screen.edid.cap144()) }
        }
        let hz = name == "cap144" ? 144.0 : 160.0
        let width = solo ? 2560 : oldMode.width
        let hidpi = solo || oldMode.pixelWidth > oldMode.width
        // AV EDID readback may precede WindowServer's updated mode table.
        // Reacquire mode objects; never re-inject EDID inside this loop.
        var selectionError: Error? = PilotError("display did not reappear")
        for _ in 0..<8 {
          do {
            let target = try Screen.ktc()
            let modes = try target.modes()
            let has160 = modes.contains { abs($0.refreshRate - 160) < 0.6 }
            guard has160 == (hz == 160) else {
              throw PilotError("waiting for refreshed mode table")
            }
            try target.select(hz, width: width, hidpi: hidpi)
            // When the second display comes online, mode IDs can be reassigned.
            for _ in 0..<3 {
              Thread.sleep(forTimeInterval: 0.4)
              guard let active = try CGDisplayCopyDisplayMode(Screen.ktc().cgID()),
                active.width == width, (active.pixelWidth > active.width) == hidpi,
                abs(active.refreshRate - hz) < 0.6
              else { throw PilotError("waiting for display layout to settle") }
            }
            selectionError = nil
            break
          } catch {
            selectionError = error
            Thread.sleep(forTimeInterval: 0.5)
          }
        }
        if let selectionError { throw selectionError }
        if solo { try Screen.ktc().setHDR(true) }
        guard let mode = try CGDisplayCopyDisplayMode(Screen.ktc().cgID()),
          abs(mode.refreshRate - hz) < 0.6
        else {
          throw PilotError("refresh rate did not remain active")
        }
        // The transaction lock excludes the daemon until mode verification completes.
        try GuardPolicy.paused(name != "cap144")
      } catch let failure {
        do {
          let current = try Screen.ktc()
          if current.edid.hash != screen.edid.hash {
            try current.configure(screen.edid.capState == false ? nil : screen.edid)
          }
          // The AV service publishes new EDID bytes before WindowServer
          // has replaced its mode objects. Re-enumerate on each retry.
          var restoreError: Error? = PilotError("previous mode unavailable")
          for _ in 0..<8 {
            Thread.sleep(forTimeInterval: 0.5)
            do {
              let back = try Screen.ktc()
              try back.select(
                oldMode.refreshRate, width: oldMode.width, hidpi: oldMode.pixelWidth > oldMode.width
              )
              try back.setHDR(oldHDR)
              restoreError = nil
              break
            } catch { restoreError = error }
          }
          if let restoreError { throw restoreError }
        } catch { throw PilotError("\(failure); rollback incomplete: \(error)") }
        throw PilotError("\(failure); previous display settings restored")
      }
    }
  }
}
