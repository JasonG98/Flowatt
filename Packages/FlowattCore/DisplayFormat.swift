import Foundation

public enum DisplayFormat {
  /// A stable menu-bar label: at most three significant digits and two decimal places.
  public static func statusRate(_ bytes: Double, bits: Bool = false) -> String {
    guard bytes.isFinite else { return "—" }
    let units =
      bits
      ? ["bps", "Kbps", "Mbps", "Gbps", "Tbps"] : ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"]
    var value = max(0, bytes)
    var unit = 0
    // Scale before converting to bits so even very large finite inputs cannot overflow.
    while value >= 1000, unit < units.count - 1 {
      value /= 1000
      unit += 1
    }
    value *= bits ? 8 : 1
    while value >= 999.5, unit < units.count - 1 {
      value /= 1000
      unit += 1
    }
    if value >= 999.5 { return "999+ \(units[unit])" }
    let decimals = unit == 0 ? 0 : (value < 10 ? 2 : value < 100 ? 1 : 0)
    let factor = pow(10.0, Double(decimals))
    value = (value * factor).rounded() / factor
    let roundedDecimals = unit == 0 ? 0 : (value < 10 ? 2 : value < 100 ? 1 : 0)
    return String(format: "%.*f %@", roundedDecimals, value, units[unit])
  }
  public static func rate(_ bytes: Double, bits: Bool = false) -> String {
    scaled(
      bytes.isFinite ? max(0, bytes) * (bits ? 8 : 1) : 0,
      units: bits
        ? ["bps", "Kbps", "Mbps", "Gbps", "Tbps"] : ["B/s", "KB/s", "MB/s", "GB/s", "TB/s"])
  }
  public static func bytes(_ value: UInt64) -> String {
    scaled(Double(value), units: ["B", "KB", "MB", "GB", "TB"])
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
  private static func scaled(_ value: Double, units: [String]) -> String {
    var value = value
    var unit = 0
    while value >= 1000, unit < units.count - 1 {
      value /= 1000
      unit += 1
    }
    return String(format: value < 100 && unit > 0 ? "%.1f %@" : "%.0f %@", value, units[unit])
  }
}
