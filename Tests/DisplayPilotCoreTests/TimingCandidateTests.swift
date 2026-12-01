import Foundation
import XCTest
@testable import DisplayPilotCore
@testable import DisplayPilotProbe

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

  func testBaseAndCTADetailedTimings() throws {
    var bytes = try input().data
    func timing(_ pos: Int, _ units: Int) {
      // 800x600 with totals 1000x650, pixel clock in units of 10 kHz.
      bytes.replaceSubrange(pos..<pos + 8, with: [
        UInt8(truncatingIfNeeded: units), UInt8(units >> 8), 32, 200, 0x30, 88, 50, 0x20,
      ])
    }
    func checked() throws -> EDID {
      for start in [0,128] {
        bytes[start + 127] = 0 &- bytes[start..<start + 127].reduce(0 as UInt8, &+)
      }
      return try EDID(bytes)
    }
    timing(54,3900)
    timing(72,7800)
    timing(132,3900)
    timing(150,7800)
    bytes[131] = 1
    let (result, offsets) = try checked().filteringDisplayTimings(maxHz: 65, maxMHz: 300)
    XCTAssertEqual(offsets,[72,150,284])
    XCTAssertEqual(result.data[75],0x10)
    XCTAssertEqual(result.data[150..<168],Data(repeating: 0, count: 18))
    XCTAssertEqual(result.data[132..<150],bytes[132..<150])
    bytes[131] = 2
    XCTAssertThrowsError(try checked().filteringDisplayTimings(maxHz: 65, maxMHz: 300))
    bytes[131] = 1
    timing(90,3900)
    XCTAssertThrowsError(try checked().filteringDisplayTimings(maxHz: 65, maxMHz: 300))
  }

  func testReportCandidateRequiresSameCaptureAndRaster() throws {
    let source = try input()
    func report(hash: String, total: Int = 2000, framebuffers: Int = 1) throws -> Data {
      let mode: [String: Any] = ["width":1920,"height":1080,"horizontalTotal":total,
                                 "verticalTotal":1100,"hz":60]
      let fb: [String: Any] = ["edidFile":"effective-1.bin","width":1920,"height":1080,
                               "singlePipeTimings":[mode]]
      return try JSONSerialization.data(withJSONObject: [
        "schemaVersion":2, "displays":[["file":"effective-1.bin","sha256":hash]],
        "timings":Array(repeating:fb,count:framebuffers),
      ])
    }
    let result = try source.candidate(from: report(hash:source.hash), filename:"effective-1.bin")
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    try source.data.write(to: dir.appendingPathComponent("effective-1.bin"))
    let reportData = try report(hash:source.hash)
    XCTAssertTrue(exportCandidate(report:reportData, directory:dir, index:1).contains("candidate-1.bin"))
    XCTAssertEqual(try Data(contentsOf:dir.appendingPathComponent("candidate-1.bin")),result.edid.data)
    XCTAssertTrue(exportCandidate(report:reportData, directory:dir, index:1).hasPrefix("未生成候选"))
    XCTAssertFalse(exportCandidate(report:reportData, directory:dir, index:2).contains(dir.path))
    XCTAssertEqual(result.removed,[284])
    XCTAssertEqual(result.hz,60)
    XCTAssertEqual(result.mhz,132)
    for bad in [try report(hash:"other"), try report(hash:source.hash,total:1999),
                try report(hash:source.hash,framebuffers:2)] {
      XCTAssertThrowsError(try source.candidate(from:bad,filename:"effective-1.bin"))
    }
  }

  func testInvalidLimitsAndEmptyOrUnchangedResult() throws {
    let source = try input()
    for limits in [(Double.nan,200.0),(60.0,Double.infinity),(30.0,300.0),(144.0,300.0)] {
      XCTAssertThrowsError(try source.filteringDetailedTimings(maxHz:limits.0,maxMHz:limits.1))
    }
  }
}
