import FlowattCore
import Foundation
import IOKit

public protocol BatterySource: Sendable {
  func sample() throws -> (battery: BatterySample, dcIn: Double?)
}

public struct SmartBatterySource: BatterySource {
  public init() {}
  public func sample() throws -> (battery: BatterySample, dcIn: Double?) {
    let service = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    guard service != 0 else { throw HardwareError("电池信息不可用") }
    defer { IOObjectRelease(service) }
    var properties: Unmanaged<CFMutableDictionary>?
    guard
      IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0)
        == KERN_SUCCESS,
      let dictionary = properties?.takeRetainedValue() as? [String: Any]
    else { throw HardwareError("电池读取失败") }
    return Self.parse(dictionary)
  }

  public static func parse(_ raw: [String: Any]) -> (battery: BatterySample, dcIn: Double?) {
    func number(_ key: String) -> Double? { (raw[key] as? NSNumber)?.doubleValue }
    let data = raw["BatteryData"] as? [String: Any] ?? [:]
    func dataNumber(_ key: String) -> Double? { (data[key] as? NSNumber)?.doubleValue }
    var battery = BatterySample()
    if let voltage = number("Voltage"), (1000...30000).contains(voltage) {
      battery.volts = voltage / 1000
    }
    if let current = (raw["InstantAmperage"] ?? raw["Amperage"]) as? NSNumber {
      let signed = Double(Int64(bitPattern: current.uint64Value))
      if abs(signed) <= 100000 { battery.amps = signed / 1000 }
    }
    if let current = number("CurrentCapacity"), let max = number("MaxCapacity"), max > 0 {
      battery.percent = min(100, Swift.max(0, current / max * 100))
    }
    battery.externalConnected = (raw["ExternalConnected"] as? Bool) ?? false
    if battery.amps.map({ $0 < -0.01 }) == true {
      battery.state = .discharging
    } else if (raw["FullyCharged"] as? Bool) == true {
      battery.state = .full
    } else if battery.externalConnected && (raw["IsCharging"] as? Bool) == true {
      battery.state = .charging
    } else {
      battery.state = battery.externalConnected ? .pluggedIn : .discharging
    }
    let timeKey = battery.state == .charging ? "AvgTimeToFull" : "AvgTimeToEmpty"
    if [.charging, .discharging].contains(battery.state), let time = number(timeKey), time > 0,
      time < 65535
    {
      battery.minutesRemaining = Int(time)
    }
    let adapter = raw["AdapterDetails"] as? [String: Any]
    if battery.externalConnected, let watts = (adapter?["Watts"] as? NSNumber)?.doubleValue,
      watts > 0
    {
      battery.adapterWatts = watts
    }
    if let temperature = number("Temperature"), (0...8000).contains(temperature) {
      battery.temperature = temperature / 100
    }
    if let cycles = number("CycleCount"), cycles >= 0, cycles < 100000 {
      battery.cycles = Int(cycles)
    }
    // Apple Silicon exposes the raw capacity inside BatteryData; nominal is only a fallback.
    let maximum =
      number("AppleRawMaxCapacity") ?? dataNumber("AppleRawMaxCapacity")
      ?? dataNumber("NominalChargeCapacity")
    let design = number("DesignCapacity") ?? dataNumber("DesignCapacity")
    if let maximum, let design, maximum > 0, design > 0 {
      battery.healthPercent = min(100, maximum / design * 100)
    }
    let telemetry = raw["PowerTelemetryData"] as? [String: Any]
    let dcIn = (telemetry?["SystemPowerIn"] as? NSNumber)?.doubleValue
    return (
      battery,
      battery.externalConnected ? dcIn.flatMap { (0...500000).contains($0) ? $0 / 1000 : nil } : nil
    )
  }
}
