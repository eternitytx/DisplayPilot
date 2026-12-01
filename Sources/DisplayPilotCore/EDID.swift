import CryptoKit
import Foundation

public struct PilotError: Error, CustomStringConvertible {
  public let description: String
  public init(_ message: String) { description = message }
}
public struct EDID {
  public let data: Data
  public static let factoryHash = "6f4da0079e74c233d914fe3633e350c601bf06240e4bd72aea0c5e9cac4d00b8"
  private static let usbCFactoryHash = "84a5757eaa74a03c6f01a1df45072fb75e098fc325508266fce18876ab25c74a"
  private static let cappedProfiles = [
    "4a84df486395669f3edff2ead7a5dfe0678bb282c51b2b53865a2a0f0f3ecfc4": "ef9f8c0983b61317c1a73f01dd82e795a246deac6d1f076f8f3a3fc346607411",
    usbCFactoryHash: "96a9df3a3d2319bbcad2d08c90294359883a0c1b4f50f8bfd349fa64ae4594e1",
  ]
  public var capState: Bool? {
    let digest = profileFingerprint
    if Self.cappedProfiles[digest] != nil { return false }
    if Self.cappedProfiles.values.contains(digest) { return true }
    return nil
  }
  var factoryFingerprint: String? {
    let digest = profileFingerprint
    return Self.cappedProfiles[digest] != nil ? digest : Self.cappedProfiles.first { $0.value == digest }?.key
  }
  // Compare verified profiles across units while keeping the raw hash for readback.
  private var profileFingerprint: String {
    guard data.count == 384, vendor == 0x4d67, product == 0x27ae,
      data[12..<16].contains(where: { $0 != 0 }) else { return hash }
    var normalized = data
    normalized.replaceSubrange(12..<16, with: [UInt8](repeating: 0, count: 4))
    normalized[127] = 0 &- normalized[..<127].reduce(0 as UInt8, &+)
    return SHA256.hash(data: normalized).map { String(format: "%02x", $0) }.joined()
  }
  func matchesIdentity(of other: EDID) -> Bool {
    data[8..<16] == other.data[8..<16] && name == other.name
  }
  func confirmsFactoryRestore(from previous: EDID) -> Bool {
    guard matchesIdentity(of: previous), capState == false else { return false }
    return previous.factoryFingerprint.map { $0 == profileFingerprint } ?? true
  }
  public let hash: String
  public var vendor: UInt32 { UInt32(data[8]) << 8 | UInt32(data[9]) }
  public var product: UInt32 { UInt32(data[11]) << 8 | UInt32(data[10]) }
  public var name: String {
    for i in stride(from: 54, through: 108, by: 18)
    where data[i..<i + 5].elementsEqual([0, 0, 0, 252, 0]) {
      return String(decoding: data[i + 5..<i + 18], as: UTF8.self).trimmingCharacters(
        in: .whitespacesAndNewlines)
    }
    return "unknown"
  }
  public init(_ input: Data) throws {
    let d = Data([UInt8](input))
    guard d.count >= 128, d.starts(with: [0, 255, 255, 255, 255, 255, 255, 0]),
      d.count == 128 * (1 + Int(d[126]))
    else { throw PilotError("EDID header/length invalid") }
    for i in stride(from: 0, to: d.count, by: 128) {
      guard d[i..<i + 128].reduce(0 as UInt8, &+) == 0 else {
        throw PilotError("block checksum at \(i)")
      }
      if i > 0, d[i] == 0x70 {
        let end = i + 5 + Int(d[i + 2])
        guard end < i + 127, d[i + 1...end].reduce(0 as UInt8, &+) == 0 else {
          throw PilotError("DisplayID checksum at \(i)")
        }
      }
    }
    data = d
    hash = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
  }
  public func summary() -> String {
    var lines = ["\(name) vendor=\(vendor) product=\(product) bytes=\(data.count) sha256=\(hash)"]
    func detailed(_ p: Int) {
      let clock = Int(data[p]) + 256 * Int(data[p + 1])
      guard clock > 0 else { return }
      func extent(_ a: Int, _ hi: Int, _ shift: Int) -> Int {
        Int(data[p + a]) + 256 * ((Int(data[p + hi]) >> shift) & 15)
      }
      let w = extent(2, 4, 4)
      let h = extent(5, 7, 4)
      let total = (w + extent(3, 4, 0)) * (h + extent(6, 7, 0))
      guard total > 0 else { return }
      lines.append(
        String(format: "0x%04x DTD %dx%d %.3f Hz", p, w, h, Double(clock) * 10000 / Double(total)))
    }
    for p in stride(from: 54, through: 108, by: 18) { detailed(p) }
    for i in stride(from: 54, through: 108, by: 18)
    where data[i..<i + 4].elementsEqual([0, 0, 0, 253]) {
      lines.append(String(format: "0x%04x range max byte=%u", i + 6, data[i + 6]))
    }
    for i in stride(from: 128, to: data.count, by: 128) {
      lines.append(String(format: "0x%04x extension=0x%02x", i, data[i]))
      if data[i] == 2 {
        let end = i + Int(data[i + 2])
        if end >= i + 4, end <= i + 127 {
          var p = i + 4
          while p < end {
            let size = Int(data[p] & 31)
            guard p + size < end else {
              lines.append("invalid CTA data block")
              break
            }
            if data[p] >> 5 == 2 {
              for k in p + 1..<p + 1 + size {
                let b = data[k]
                let vic = (129...192).contains(b) ? b & 127 : b
                lines.append(String(format: "0x%04x CTA VIC %d", k, vic))
              }
            }
            p += size + 1
          }
          for t in stride(from: end, to: i + 127, by: 18) where t + 18 <= i + 127 { detailed(t) }
        }
      }
      guard data[i] == 0x70 else { continue }
      var j = i + 5
      let end = j + Int(data[i + 2])
      while j + 3 <= end {
        let count = Int(data[j + 2])
        let first = j + 3
        guard first + count <= end else { break }
        if data[j] == 3 || data[j] == 0x22 {
          for t in stride(from: first, to: first + count, by: 20) where t + 20 <= first + count {
            func word(_ k: Int) -> Int { 1 + Int(data[t + k]) + 256 * Int(data[t + k + 1]) }
            let clock = (word(0) + 65536 * Int(data[t + 2])) * (data[j] == 3 ? 10000 : 1000)
            let hz = Double(clock) / Double((word(4) + word(6)) * (word(12) + word(14)))
            lines.append(String(format: "0x%04x %dx%d %.3f Hz", t, word(4), word(12), hz))
          }
        }
        j = first + count
      }
    }
    return lines.joined(separator: "\n")
  }
  // This profile was audited against the saved binary. Refuse unknown firmware.
  public func cap144() throws -> EDID {
    let digest = profileFingerprint
    guard let expected = Self.cappedProfiles[digest] else {
      throw PilotError("automatic patch requires the verified M27P6S capture")
    }
    var b = data
    b[0x60] = 144
    b[0x107] = 20  // one remaining 20-byte Type I descriptor
    if digest == Self.usbCFactoryHash {
      // USB-C also advertises 1080p160 and 1440p160 as traditional DTDs.
      b.replaceSubrange(0x48..<0x5a, with: [0, 0, 0, 0x10] + Array(repeating: UInt8(0), count: 14))
      b.replaceSubrange(0xd4..<0xe6, with: repeatElement(UInt8(0), count: 18))
      b[0x63] = 134  // range maximum pixel clock rounded up from 1332.75 MHz
      // Keep the first Type I timing. The separate 4K120 entry clocks 1477.68 MHz.
      b[0x102] = 23
      b.replaceSubrange(0x11c..<0x17f, with: repeatElement(UInt8(0), count: 99))
    } else {
      b.replaceSubrange(0x11c..<0x130, with: repeatElement(UInt8(0), count: 20))
    }
    func checksum(_ range: Range<Int>) -> UInt8 { 0 &- b[range].reduce(0 as UInt8, &+) }
    b[127] = checksum(0..<127)
    b[255] = checksum(128..<255)
    let sectionEnd = 261 + Int(b[258])
    b[sectionEnd] = checksum(257..<sectionEnd)
    b[383] = checksum(256..<383)
    let result = try EDID(b)
    guard result.profileFingerprint == expected, result.matchesIdentity(of: self) else { throw PilotError("patched profile digest mismatch") }
    return result
  }
}
