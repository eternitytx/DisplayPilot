import XCTest
@testable import DisplayPilotProbe

final class ProbeCandidateTests: XCTestCase {
  func testRequiresPhysicalProgressiveAndExplicitSinglePipe() throws {
    let timing: [String: Any] = [
      "ID": 42, "HorizontalPipeCount": 1, "VerticalPipeCount": 1,
      "IsVirtual": false, "IsInterlaced": false, "IsSplit": false,
      "HorizontalAttributes": ["Active": 3840, "Total": 4000],
      "VerticalAttributes": ["Active": 2160, "Total": 2200, "PreciseSyncRate": 120 * 65536],
    ]
    var row = try XCTUnwrap(singlePipeCandidate(timing, activeID: 42))
    XCTAssertEqual(row["estimatedPixelMHz"] as? Double, 1056)
    XCTAssertNil(row["driverColorModes"])
    for key in ["IsVirtual", "IsInterlaced", "IsSplit", "HorizontalPipeCount", "VerticalPipeCount"] {
      var changed = timing
      changed.removeValue(forKey: key)
      XCTAssertNil(singlePipeCandidate(changed, activeID: 42))
      changed[key] = key.hasSuffix("Count") ? 2 as Any : true as Any
      XCTAssertNil(singlePipeCandidate(changed, activeID: 42))
    }
    var colored = timing
    colored["UnsafeColorElementIDs"] = [2]
    colored["DSCRequiredColorElementIDs"] = [1]
    colored["ColorModes"] = [1,2,3].map { ["ID": $0, "Depth": 10, "IsVirtual": $0 == 3] as [String: Any] }
    row = try XCTUnwrap(singlePipeCandidate(colored, activeID: 0))
    let colors = try XCTUnwrap(row["driverColorModes"] as? [[String: Any]])
    XCTAssertEqual(colors.count, 1)
    XCTAssertEqual(colors.first?["requiresDSC"] as? Bool, true)
    XCTAssertEqual(colors.first?["Depth"] as? Int, 10)
    XCTAssertNil(colors.first?["EOTF"])
  }
}
