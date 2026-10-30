import Foundation
import Testing

@testable import FlowattPlatform

@Test func decodesSMCFloatAndSignedFixedPointWithoutAlignmentAssumptions() {
  #expect(SMCCodec.decode(type: "flt ", bytes: [0, 0, 0x20, 0x41]) == 10)
  #expect(SMCCodec.decode(type: "sp78", bytes: [0xff, 0x80]) == -0.5)
  #expect(SMCCodec.decode(type: "fpe2", bytes: [0x5d, 0xc0]) == 6000)
  #expect(SMCCodec.decode(type: "flt ", bytes: [0, 0, 0x80, 0x7f]) == nil)
  #expect(SMCCodec.decode(type: "ui16", bytes: [1]) == nil)
  #expect(SMCCodec.decode(type: "????", bytes: [0, 0]) == nil)
  #expect(SMCCodec.encode(20000, type: "fpe2") == nil)
}

@Test func batteryUnsignedCurrentIsDecodedAsSigned() {
  let raw: [String: Any] = [
    "Voltage": 12000, "InstantAmperage": NSNumber(value: UInt64.max - 999),
    "CurrentCapacity": 50, "MaxCapacity": 100, "ExternalConnected": true,
    "IsCharging": true, "AvgTimeToEmpty": 65535,
  ]
  let battery = SmartBatterySource.parse(raw).battery
  #expect(battery.amps == -1)
  #expect(battery.watts == -12)
  #expect(battery.state == .discharging)
  #expect(battery.minutesRemaining == nil)
}

@Test func batteryHealthUsesRawCapacityRatherThanPercentCapacity() {
  let raw: [String: Any] = [
    "MaxCapacity": 100, "BatteryData": ["NominalChargeCapacity": 5400, "DesignCapacity": 6000],
    "ExternalConnected": true, "FullyCharged": true, "Amperage": 0,
    "PowerTelemetryData": ["SystemPowerIn": 20000],
  ]
  let sample = SmartBatterySource.parse(raw)
  #expect(sample.battery.healthPercent == 90)
  #expect(sample.battery.state == .full)
  #expect(sample.dcIn == 20)
}
