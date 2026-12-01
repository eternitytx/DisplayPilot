import Foundation
import XCTest
@testable import DisplayPilotCore

final class ProfileIdentityTests: XCTestCase {
  func testVerifiedProfilesPreserveUnitIdentity() throws {
    guard let folder = ProcessInfo.processInfo.environment["DISPLAYPILOT_EDID_FIXTURES"] else {
      throw XCTSkip("Set DISPLAYPILOT_EDID_FIXTURES to the directory containing the original captures")
    }
    let cases = [
      ("original_edid.bin", Presets.cappedHash),
      ("usb-c-original.bin", "96a9df3a3d2319bbcad2d08c90294359883a0c1b4f50f8bfd349fa64ae4594e1"),
    ]
    for (filename, expected) in cases {
      let raw = try Data(contentsOf: URL(fileURLWithPath: folder).appendingPathComponent(filename))
      let original = try EDID(raw)
      XCTAssertEqual(try original.cap144().hash, expected)
      var bytes = raw
      bytes[12] ^= 0x73
      bytes[127] = 0 &- bytes[..<127].reduce(0 as UInt8, &+)
      let sibling = try EDID(bytes)
      let patched = try sibling.cap144()
      XCTAssertNotEqual(sibling.hash, original.hash)
      XCTAssertEqual(patched.capState, true)
      XCTAssertEqual(patched.data[12..<16], bytes[12..<16])
      XCTAssertTrue(sibling.confirmsFactoryRestore(from: patched))
      XCTAssertFalse(original.confirmsFactoryRestore(from: patched))
      for offset in [17, 130] {
        var changed = bytes
        changed[offset] ^= 1
        let start = offset / 128 * 128
        changed[start + 127] = 0 &- changed[start..<start + 127].reduce(0 as UInt8, &+)
        let unknown = try EDID(changed)
        XCTAssertNil(unknown.capState)
        XCTAssertThrowsError(try unknown.cap144())
      }
    }
  }
}
