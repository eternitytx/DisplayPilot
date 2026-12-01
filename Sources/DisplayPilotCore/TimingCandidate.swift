import Foundation

extension EDID {
  /// Offline DisplayID-only filtering. Other timing sources require separate review.
  public func filteringDetailedTimings(maxHz: Double, maxMHz: Double) throws -> (EDID, [Int]) {
    guard maxHz.isFinite, maxMHz.isFinite, maxHz > 0, maxMHz > 0 else {
      throw PilotError("limits must be positive finite numbers")
    }
    var output = data
    var removed = [Int]()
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
    guard !removed.isEmpty else { throw PilotError("no DisplayID detailed timings exceed these limits") }
    return (try EDID(output), removed)
  }
}
