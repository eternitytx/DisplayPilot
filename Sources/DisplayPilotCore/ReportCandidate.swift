import Foundation

private struct ProbeReport: Decodable {
  struct Display: Decodable { let sha256, file: String? }
  struct Timing: Decodable {
    struct Mode: Decodable {
      let width, height, horizontalTotal, verticalTotal: Int
      let hz: Double
    }
    let edidFile: String?
    let width, height: Int?
    let singlePipeTimings: [Mode]?
  }
  let schemaVersion: Int?
  let displays: [Display]
  let timings: [Timing]
}

extension EDID {
  /// Choose a driver candidate only if the same raster and clock are encoded in the source.
  public func candidate(from report: Data, filename: String) throws -> (edid: EDID, hz: Double, mhz: Double, removed: [Int]) {
    let probe = try JSONDecoder().decode(ProbeReport.self, from: report)
    guard probe.schemaVersion == 2 else { throw PilotError("export a new DisplayPilot probe report") }
    let displays = probe.displays.filter { $0.file == filename }
    let timings = probe.timings.filter { $0.edidFile == filename }
    guard displays.count == 1, displays[0].sha256 == hash, timings.count == 1,
          let timing = timings.first, let width = timing.width, let height = timing.height else {
      throw PilotError("report must uniquely identify this EDID file, digest and framebuffer")
    }
    var clocks = [(hz: Double, mhz: Double)]()
    func consider(_ w: Int, _ h: Int, _ ht: Int, _ vt: Int, _ clock: Double) {
      guard w == width, h == height, ht >= w, vt >= h, w > 0, h > 0 else { return }
      let hz = clock / (Double(ht) * Double(vt))
      // PreciseSyncRate uses 16 fractional bits. DCP can also round nominal refresh.
      if timing.singlePipeTimings?.contains(where: {
        $0.width == w && $0.height == h && $0.horizontalTotal == ht && $0.verticalTotal == vt
          && abs($0.hz - hz) <= 0.01
      }) == true { clocks.append((hz, clock / 1e6)) }
    }
    func dtd(_ p: Int) {
      let units = Int(data[p]) + Int(data[p+1]) * 256
      guard units > 0, data[p+17] & 0x80 == 0 else { return }
      func sizes(_ i: Int) -> (Int, Int) {
        (Int(data[i]) + Int(data[i+2] >> 4) * 256, Int(data[i+1]) + Int(data[i+2] & 15) * 256)
      }
      let (w, hb) = sizes(p+2), (h, vb) = sizes(p+5)
      consider(w, h, w+hb, h+vb, Double(units)*10000)
    }
    for p in stride(from: 54, through: 108, by: 18) { dtd(p) }
    for block in stride(from: 128, to: data.count, by: 128) {
      if data[block] == 2, (4...127).contains(data[block+2]) {
        for p in stride(from: block+Int(data[block+2]), to: block+127, by: 18) where p+18 <= block+127 { dtd(p) }
      }
      guard data[block] == 0x70 else { continue }
      var p = block+5
      let end = p+Int(data[block+2])
      while p+3 <= end {
        let next = p+3+Int(data[p+2])
        guard next <= end else { throw PilotError("invalid DisplayID record length") }
        if [0x03,0x22].contains(data[p]) {
          for i in stride(from: p+3, to: next, by: 20) where i+20 <= next && data[i+3] & 0x10 == 0 {
            func word(_ offset: Int) -> Int { 1 + Int(data[i+offset]) + Int(data[i+offset+1])*256 }
            let clock = Double(word(0) + Int(data[i+2])*65536) * (data[p] == 3 ? 10000 : 1000)
            consider(word(4), word(12), word(4)+word(6), word(12)+word(14), clock)
          }
        }
        p = next
      }
    }
    guard let best = clocks.max(by: { a, b in a.hz == b.hz ? a.mhz > b.mhz : a.hz < b.hz }) else {
      throw PilotError("no matching single-pipe detailed timing for this output resolution")
    }
    let (result, removed) = try filteringDisplayTimings(maxHz: best.hz, maxMHz: best.mhz)
    return (result, best.hz, best.mhz, removed)
  }
}
