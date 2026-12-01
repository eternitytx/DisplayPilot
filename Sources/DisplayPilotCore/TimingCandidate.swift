import Foundation

extension EDID {
  /// Offline DisplayID-only filtering. Other timing sources require separate review.
  public func filteringDetailedTimings(maxHz: Double, maxMHz: Double) throws -> (EDID, [Int]) {
    try filterTimings(maxHz: maxHz, maxMHz: maxMHz, includeDTD: false)
  }

  public func filteringDisplayTimings(maxHz: Double, maxMHz: Double) throws -> (EDID, [Int]) {
    try filterTimings(maxHz: maxHz, maxMHz: maxMHz, includeDTD: true)
  }

  private func filterTimings(maxHz: Double, maxMHz: Double, includeDTD: Bool) throws -> (EDID, [Int]) {
    guard maxHz.isFinite, maxMHz.isFinite, maxHz > 0, maxMHz > 0 else {
      throw PilotError("limits must be positive finite numbers")
    }
    var output = data
    var removed = [Int]()
    if includeDTD {
      // Keep the first base DTD and preserve the ordinal of every retained DTD.
      func trim(_ slots: [Int], protected: Int, base: Bool) throws {
        var dropping = false
        var ordinal = 0
        for p in slots where data[p] != 0 || data[p + 1] != 0 {
          let clock = Double(Int(data[p]) + 256 * Int(data[p + 1])) * 10000
          func total(_ i: Int) -> Int {
            let high = Int(data[i + 2])
            return Int(data[i]) + Int(data[i + 1]) + 256 * ((high >> 4) + (high & 15))
          }
          let pixels = total(p + 2) * total(p + 5)
          guard pixels > 0, data[p + 17] & 0x80 == 0 else {
            throw PilotError("invalid or interlaced DTD at byte \(p) requires review")
          }
          if clock > maxMHz * 1e6 || clock / Double(pixels) > maxHz {
            guard ordinal >= protected else { throw PilotError("preferred/native DTD at byte \(p) exceeds limits") }
            dropping = true
            removed.append(p)
            output.replaceSubrange(p..<p + 18, with: Data(repeating: 0, count: 18))
            if base { output[p + 3] = 0x10 } // EDID dummy descriptor
          } else if dropping {
            throw PilotError("removal would renumber a retained DTD at byte \(p)")
          }
          ordinal += 1
        }
      }
      try trim([54,72,90,108], protected: 1, base: true)
      for start in stride(from: 128, to: data.count, by: 128) where data[start] == 2 {
        let offset = Int(data[start + 2])
        if offset == 0 { continue }
        guard data[start + 1] == 3, (4...127).contains(offset) else { throw PilotError("unsupported CTA layout") }
        var p = start + 4
        while p < start + offset {
          let count = Int(data[p] & 31)
          guard p + count < start + offset else { throw PilotError("invalid CTA data block size") }
          if data[p] >> 5 == 7, count > 0, [0x0d, 0x22].contains(data[p + 1]) {
            throw PilotError("CTA timing references require manual review")
          }
          p += count + 1
        }
        let slots = stride(from: start + offset, to: start + 127, by: 18).filter { $0 + 18 <= start + 127 }
        try trim(slots, protected: Int(data[start + 3] & 15), base: false)
        output[start + 127] = 0 &- output[start..<start + 127].reduce(0 as UInt8, &+)
      }
      output[127] = 0 &- output[..<127].reduce(0 as UInt8, &+)
    }
    for start in stride(from: 128, to: data.count, by: 128) {
      guard data[start] == 0x70 else { continue }
      let version = data[start + 1]
      guard [0x12, 0x13, 0x20].contains(version), data[start + 4] == 0 else {
        throw PilotError("unsupported or chained DisplayID section at byte \(start)")
      }
      let first = start + 5
      let end = first + Int(data[start + 2])
      var p = first
      var payload = Data()
      var changed = false
      var kept = 0
      while p < end {
        if data[p] == 0 && data[p..<end].allSatisfy({ $0 == 0 }) { break }
        guard end - p >= 3 else { throw PilotError("truncated data block at byte \(p)") }
        let tag = data[p], count = Int(data[p + 2]), next = p + 3 + count
        guard next <= end else { throw PilotError("invalid data block length at byte \(p)") }
        // Only rewrite sections containing independent, standard-size timing records.
        // Unknown blocks may contain indices into a timing list.
        guard tag == (version == 0x20 ? 0x22 : 0x03), data[p + 1] <= 1,
              count > 0, count.isMultiple(of: 20) else {
          throw PilotError(String(format: "unsupported DisplayID block 0x%02x at byte %d", tag, p))
        }
        var records = Data()
        for pos in stride(from: p + 3, to: next, by: 20) {
          guard data[pos + 3] & 0x10 == 0 else {
            throw PilotError("interlaced DisplayID timing at byte \(pos) requires review")
          }
          func dimension(_ offset: Int) -> Int {
            1 + Int(data[pos + offset]) + Int(data[pos + offset + 1]) * 256
          }
          let units = 1 + Int(data[pos]) + Int(data[pos + 1]) * 256 + Int(data[pos + 2]) * 65536
          let clock = Double(units) * (tag == 0x03 ? 10000 : 1000)
          let total = (dimension(4) + dimension(6)) * (dimension(12) + dimension(14))
          if clock > maxMHz * 1e6 || clock / Double(total) > maxHz {
            removed.append(pos)
            changed = true
          } else {
            records.append(contentsOf: data[pos..<pos + 20])
            kept += 1
          }
        }
        if !records.isEmpty {
          payload.append(contentsOf: [tag, data[p + 1], UInt8(records.count)])
          payload.append(records)
        }
        p = next
      }
      guard changed else { continue }
      guard kept > 0 else { throw PilotError("limits remove every timing in section at byte \(start)") }
      guard data[(end + 1)..<(start + 127)].allSatisfy({ $0 == 0 }) else {
        throw PilotError("unexpected data after DisplayID checksum at byte \(end)")
      }
      output[start + 2] = UInt8(payload.count)
      output.replaceSubrange(first..<start + 127, with: payload + Data(repeating: 0, count: start + 127 - first - payload.count))
      let check = first + payload.count
      output[check] = 0 &- output[(start + 1)..<check].reduce(0 as UInt8, &+)
      output[start + 127] = 0 &- output[start..<start + 127].reduce(0 as UInt8, &+)
    }
    guard !removed.isEmpty else { throw PilotError("no supported detailed timings exceed these limits") }
    return (try EDID(output), removed)
  }
}
