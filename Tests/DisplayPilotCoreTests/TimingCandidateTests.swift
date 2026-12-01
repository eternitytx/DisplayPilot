import Foundation
import XCTest
@testable import DisplayPilotCore

final class TimingCandidateTests: XCTestCase {
  private func input(version: UInt8 = 0x20, revision: UInt8 = 0, flags: UInt8 = 0,
                     extra: [UInt8] = []) throws -> EDID {
    var b = Data(repeating: 0, count: 384)
    b.replaceSubrange(0..<8, with: [0,255,255,255,255,255,255,0])
    b[8] = 0x12; b[9] = 0x34; b[126] = 2
    b[128] = 2; b[129] = 3; b[130] = 4
    // A synthetic 1920x1080 display with 2000x1100 total pixels at 60 and 120 Hz.
    let typeI = version < 0x20
    var block: [UInt8] = [typeI ? 3 : 0x22, revision, 40]
    for hz in [60,120] {
      let encoded = hz * 2000 * 1100 / (typeI ? 10000 : 1000) - 1
      block += [UInt8(truncatingIfNeeded: encoded), UInt8(truncatingIfNeeded: encoded >> 8),
                UInt8(truncatingIfNeeded: encoded >> 16), flags,
                0x7f,7,79,0,7,0,3,0,0x37,4,19,0,2,0,1,0]
    }
    block += extra
    b.replaceSubrange(256..<261, with: [0x70,version,UInt8(block.count),0,0])
    b.replaceSubrange(261..<261+block.count, with: block)
    b[261+block.count] = 0 &- b[257..<261+block.count].reduce(0 as UInt8, &+)
    for i in [0,128,256] { b[i+127] = 0 &- b[i..<i+127].reduce(0 as UInt8, &+) }
    return try EDID(b)
  }

  func testUnrelatedModelBothVersionsAndChecksums() throws {
    for version: UInt8 in [0x12,0x13,0x20] {
      let source = try input(version: version)
      for limits in [(60.0,300.0),(144.0,132.0)] {
        let (result, offsets) = try source.filteringDetailedTimings(maxHz: limits.0, maxMHz: limits.1)
        XCTAssertEqual(offsets, [284])
        XCTAssertEqual(source.data[..<256], result.data[..<256])
        XCTAssertEqual(source.data[264..<284], result.data[264..<284])
        XCTAssertEqual(result.data[258],23)
        XCTAssertEqual(result.data[263],20)
        XCTAssertEqual(result.data[257...284].reduce(0 as UInt8, &+),0)
        XCTAssertEqual(result.data[256...383].reduce(0 as UInt8, &+),0)
      }
    }
  }

  func testDeclinesUnknownBlockExtendedRecordsAndInterlace() throws {
    for source in [try input(extra:[0x55,0,1,1]),try input(revision:0x10),try input(flags:0x10)] {
      XCTAssertThrowsError(try source.filteringDetailedTimings(maxHz:60,maxMHz:200))
    }
  }

  func testInvalidLimitsAndEmptyOrUnchangedResult() throws {
    let source = try input()
    for limits in [(Double.nan,200.0),(60.0,Double.infinity),(30.0,300.0),(144.0,300.0)] {
      XCTAssertThrowsError(try source.filteringDetailedTimings(maxHz:limits.0,maxMHz:limits.1))
    }
  }
}
