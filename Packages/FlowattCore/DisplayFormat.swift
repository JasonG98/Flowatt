import Foundation

public enum DisplayFormat {
  private static let rateUnits = ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
  private static let bitRateUnits = ["bps", "Kbps", "Mbps", "Gbps", "Tbps"]
  private static let byteUnits = ["B", "KB", "MB", "GB", "TB"]

  /// A stable menu-bar label: at most three significant digits and two decimal places.
  public static func statusRate(_ bytes: Double, bits: Bool = false) -> String {
    guard bytes.isFinite else { return "—" }
    return scaled(
      max(0, bytes), units: bits ? bitRateUnits : rateUnits, multiplier: bits ? 8 : 1
    ) { unit, value in unit == 0 ? 0 : value < 10 ? 2 : value < 100 ? 1 : 0 }
  }
  public static func rate(_ bytes: Double, bits: Bool = false) -> String {
    scaled(
      bytes.isFinite ? max(0, bytes) : 0, units: bits ? bitRateUnits : rateUnits,
      multiplier: bits ? 8 : 1, decimals: detailDecimals)
  }
  public static func bytes(_ value: UInt64) -> String {
    scaled(Double(value), units: byteUnits, decimals: detailDecimals)
  }
  public static func watts(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "— W" }
    return String(format: "%.1f W", value)
  }
  /// The number in the menu bar's compact power label.
  public static func statusWattValue(_ value: Double?) -> String {
    guard let value, value.isFinite, value >= 0 else { return "—" }
    let rounded = value.rounded()
    return rounded > 99 ? "99+" : String(format: "%.0f", rounded)
  }

  /// Splits a "value unit" label for views that render the unit at a different size.
  public static func parts(_ formatted: String) -> (value: String, unit: String) {
    let parts = formatted.split(separator: " ", maxSplits: 1).map(String.init)
    return (parts.first ?? "—", parts.count > 1 ? parts[1] : "")
  }

  private static func detailDecimals(unit: Int, value: Double) -> Int {
    unit > 0 && value < 100 ? 1 : 0
  }

  /// The single scale → round → re-scale engine behind every byte/rate label. Rounding is
  /// applied after choosing decimals from the current unit and repeated whenever it crosses
  /// into the next unit, so a label can never grow a fourth digit ("1000 KB/s"). Rounding is
  /// decimal half-up (`.rounded()`, away from zero); the previous printf path rounded binary
  /// half-even, so a few detail labels shift by one in the last digit (locked by tests). The
  /// menu-bar `statusRate` output is unchanged.
  private static func scaled(
    _ raw: Double, units: [String], multiplier: Double = 1,
    decimals: (_ unit: Int, _ value: Double) -> Int
  ) -> String {
    var value = max(0, raw)
    var unit = 0
    // Normalize before multiplying by 8 so even the largest finite input cannot overflow.
    while value >= 1000, unit < units.count - 1 {
      value /= 1000
      unit += 1
    }
    value *= multiplier
    while value >= 1000, unit < units.count - 1 {
      value /= 1000
      unit += 1
    }
    while true {
      let factor = pow(10.0, Double(decimals(unit, value)))
      let rounded = (value * factor).rounded() / factor
      guard rounded >= 1000 else {
        return String(format: "%.*f %@", decimals(unit, rounded), rounded, units[unit])
      }
      guard unit < units.count - 1 else { return "999+ \(units[unit])" }
      value = rounded / 1000
      unit += 1
    }
  }
}
