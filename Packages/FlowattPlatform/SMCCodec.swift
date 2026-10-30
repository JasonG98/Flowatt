import Foundation

public enum SMCCodec {
  public static func decode(type: String, bytes: [UInt8]) -> Double? {
    let value: Double?
    switch type {
    case "ui8 ": value = bytes.first.map(Double.init)
    case "ui16" where bytes.count >= 2: value = Double(word(bytes))
    case "ui32" where bytes.count >= 4:
      value = Double(bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) })
    case "flt " where bytes.count >= 4:
      let bits = bytes.prefix(4).enumerated().reduce(UInt32(0)) {
        $0 | (UInt32($1.element) << ($1.offset * 8))
      }
      value = Double(Float(bitPattern: bits))
    default:
      guard bytes.count >= 2, type.count == 4,
        let fraction = type.last.flatMap({ Int(String($0), radix: 16) })
      else { return nil }
      if type.hasPrefix("sp") {
        value = Double(Int16(bitPattern: word(bytes))) / pow(2, Double(fraction))
      } else if type.hasPrefix("fp") {
        value = Double(word(bytes)) / pow(2, Double(fraction))
      } else {
        value = nil
      }
    }
    return value.flatMap { $0.isFinite ? $0 : nil }
  }
  public static func encode(_ value: Double, type: String) -> [UInt8]? {
    guard value.isFinite, value >= 0 else { return nil }
    switch type {
    case "ui8 " where value <= 255: return [UInt8(value)]
    case "flt " where value <= Double(Float.greatestFiniteMagnitude):
      let bits = Float(value).bitPattern
      return (0..<4).map { UInt8(truncatingIfNeeded: bits >> ($0 * 8)) }
    case "fpe2" where value <= 16383:
      let word = UInt16(value * 4)
      return [UInt8(word >> 8), UInt8(truncatingIfNeeded: word)]
    default: return nil
    }
  }
  private static func word(_ bytes: [UInt8]) -> UInt16 {
    (UInt16(bytes[0]) << 8) | UInt16(bytes[1])
  }
}
