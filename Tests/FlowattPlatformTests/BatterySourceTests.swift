import Foundation
import Testing

@testable import FlowattPlatform

/// Trimmed, desensitized `ioreg -rn AppleSmartBattery` shape from a MacBookPro18,3.
/// Only capacity/state keys are kept; no serial numbers, UUIDs or identifiers are recorded.
private func appleSiliconBattery() -> [String: Any] {
  [
    "Voltage": 12100,
    "InstantAmperage": -1200,
    "CurrentCapacity": 100,
    "MaxCapacity": 100,
    "ExternalConnected": false,
    "BatteryData": [
      "AppleRawMaxCapacity": 5204,
      "DesignCapacity": 6075,
      "NominalChargeCapacity": 5354,
    ],
  ]
}

@Test func healthPrefersRawCapacityInsideBatteryData() {
  let battery = SmartBatterySource.parse(appleSiliconBattery()).battery
  let health = battery.healthPercent ?? 0
  // 5204 / 6075 = 85.65%; the nominal fallback (5354 / 6075 = 88.13%) is what the old
  // lookup order reported on this machine (review P2-1).
  #expect(abs(health - 85.65) < 0.05)
  #expect(abs(health - 5354.0 / 6075 * 100) > 1)
}

@Test func healthPrefersTopLevelRawCapacityOverBatteryData() {
  var raw = appleSiliconBattery()
  raw["AppleRawMaxCapacity"] = 6000
  let health = SmartBatterySource.parse(raw).battery.healthPercent ?? 0
  #expect(abs(health - 6000.0 / 6075 * 100) < 0.05)
}

@Test func healthFallsBackToNominalCapacityWhenRawIsMissing() {
  let raw: [String: Any] = [
    "BatteryData": ["NominalChargeCapacity": 5400, "DesignCapacity": 6000]
  ]
  #expect(SmartBatterySource.parse(raw).battery.healthPercent == 90)
}

@Test func healthClampsCapacityAboveDesignCapacity() {
  let raw: [String: Any] = [
    "BatteryData": ["AppleRawMaxCapacity": 7000, "DesignCapacity": 6000]
  ]
  #expect(SmartBatterySource.parse(raw).battery.healthPercent == 100)
}

@Test func healthIsUnavailableWithoutPositiveCapacities() {
  let raw: [String: Any] = ["BatteryData": ["AppleRawMaxCapacity": 0, "DesignCapacity": 6000]]
  #expect(SmartBatterySource.parse(raw).battery.healthPercent == nil)
}
