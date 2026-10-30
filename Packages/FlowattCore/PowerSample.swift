import Foundation

public enum BatteryState: String, Sendable, Codable {
  case charging = "充电中"
  case discharging = "放电中"
  case full = "已充满"
  case pluggedIn = "已接电源，未充电"
}

public struct BatterySample: Sendable, Codable {
  public var percent: Double?
  public var volts: Double?
  public var amps: Double?
  public var externalConnected: Bool = false
  public var state: BatteryState = .discharging
  public var minutesRemaining: Int?
  public var adapterWatts: Double?
  public var temperature: Double?
  public var cycles: Int?
  public var healthPercent: Double?
  public var watts: Double? {
    guard let volts, let amps else { return nil }
    return volts * amps
  }
  public init() {}
}

public struct FanSample: Sendable, Codable, Identifiable, Equatable {
  public let id: Int
  public let current: Double
  /// SMC-reported minimum, not a lower bound on current RPM in automatic mode.
  public let minimum: Double
  public let maximum: Double
  public let mode: Int?
  public init(id: Int, current: Double, minimum: Double, maximum: Double, mode: Int? = nil) {
    self.id = id
    self.current = current
    self.minimum = minimum
    self.maximum = maximum
    self.mode = mode
  }
}

public struct PowerSample: Sendable, Codable {
  public var detailsLoaded = false
  public var systemWatts: Double?
  public var dcInWatts: Double?
  public var estimated: Bool = false
  public var battery: BatterySample?
  public var fans: [FanSample] = []
  public var fanCount: Int?
  public var temperature: Double?
  public var source: String = "不可用"
  public init() {}
}

public enum PowerMath {
  public static func system(direct: Double?, dcIn: Double?, battery: Double?, external: Bool) -> (
    watts: Double?, estimated: Bool
  ) {
    if let direct, direct.isFinite, direct > 0, direct <= 500 { return (direct, false) }
    if external, let dcIn, let battery, dcIn.isFinite, battery.isFinite,
      dcIn >= 0, dcIn - battery >= 0, dcIn - battery <= 500
    {
      return (dcIn - battery, true)
    }
    if !external, let battery, battery.isFinite, battery < 0, battery >= -500 {
      return (-battery, true)
    }
    return (nil, false)
  }
}
