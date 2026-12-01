import Foundation
import XCTest
@testable import DisplayPilotCore

final class DisplaySelectionTests: XCTestCase {
  private func device(_ path: String, serial: UInt32 = 0) throws -> Screen {
    var bytes = Data(repeating: 0, count: 128)
    bytes.replaceSubrange(0..<8, with: [0,255,255,255,255,255,255,0])
    for i in 0..<4 { bytes[12+i] = UInt8(truncatingIfNeeded: serial >> (8*i)) }
    bytes[57] = 0xfc
    bytes.replaceSubrange(59..<72, with: "Example LCD  ".utf8)
    bytes[127] = 0 &- bytes[..<127].reduce(0 as UInt8, &+)
    let edid = try EDID(bytes)
    return Screen(av: NSData(), path: path, edid: edid)
  }

  func testPairingRequiresUniqueIdentityOnBothSides() throws {
    let first: UInt32 = 0x12345678
    let a = try device("A", serial: first), b = try device("B", serial: 42)
    func paired(_ devices: [Screen], _ serials: [UInt32]) -> [String?] {
      let outputs = serials.enumerated().map {
        Screen.OutputIdentity(id: UInt32($0.offset + 1), vendor: 0, model: 0, serial: $0.element)
      }
      return Screen.pair(devices: devices, outputs: outputs).map { $0.device?.path }
    }
    XCTAssertEqual(paired([a,b], [42,first]), ["B","A"])
    XCTAssertEqual(paired([a,b], [42,42]), [nil,nil])
    XCTAssertEqual(paired([a,b], [0,first]), [nil,"A"])
    XCTAssertEqual(paired([a,try device("B", serial: first)], [first]), [nil])
    XCTAssertEqual(paired([a], [42]), [nil])
    XCTAssertEqual(paired([a], [0]), ["A"])
  }

  func testExactSelectorHandlesIdenticalModels() throws {
    let a = try device("IOService:/portA"), b = try device("IOService:/portB")
    XCTAssertEqual(try Screen.matching("Example LCD", in: [a]).path, a.path)
    XCTAssertThrowsError(try Screen.matching("Example LCD", in: [a,b]))
    XCTAssertEqual(try Screen.matching(b.path, in: [a,b]).path, b.path)
    XCTAssertThrowsError(try Screen.matching("Example", in: [a]))
    XCTAssertThrowsError(try Screen.matching(a.path, in: []))
  }
}
