import Foundation
import XCTest
@testable import DisplayPilotCore

final class DisplaySelectionTests: XCTestCase {
  func testExactSelectorHandlesIdenticalModels() throws {
    var bytes = Data(repeating: 0, count: 128)
    bytes.replaceSubrange(0..<8, with: [0,255,255,255,255,255,255,0])
    bytes[57] = 0xfc
    bytes.replaceSubrange(59..<72, with: "Example LCD  ".utf8)
    bytes[127] = 0 &- bytes[..<127].reduce(0 as UInt8, &+)
    let edid = try EDID(bytes)
    let a = Screen(av: NSData(), path: "IOService:/portA", edid: edid)
    let b = Screen(av: NSData(), path: "IOService:/portB", edid: edid)
    XCTAssertEqual(try Screen.matching("Example LCD", in: [a]).path, a.path)
    XCTAssertThrowsError(try Screen.matching("Example LCD", in: [a,b]))
    XCTAssertEqual(try Screen.matching(b.path, in: [a,b]).path, b.path)
    XCTAssertThrowsError(try Screen.matching("Example", in: [a]))
    XCTAssertThrowsError(try Screen.matching(a.path, in: []))
  }
}
