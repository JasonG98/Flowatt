import FlowattCore
import Foundation
import Testing

@testable import FlowattPlatform

private struct SensorFixture: SMCWriteSource {
  let values: [String: Double]
  func read(_ key: String) throws -> SMCReading {
    guard let value = values[key], let bytes = SMCCodec.encode(value, type: "flt ") else {
      throw SMCKeyError(key: key, result: 0xE000_02F0)
    }
    return SMCReading(key: key, type: "flt ", bytes: bytes)
  }
  func write(_ key: String, value: Double) throws { Issue.record("Unexpected write to \(key)") }
}

/// Counts calls across the sampling actor and the test task under a lock.
private final class CountingBattery: BatterySource, @unchecked Sendable {
  private let lock = NSLock()
  private var count = 0
  var readCount: Int { lock.withLock { count } }
  func sample() throws -> (battery: BatterySample, dcIn: Double?) {
    lock.withLock { count += 1 }
    var battery = BatterySample()
    battery.volts = 12
    battery.amps = -1
    return (battery, nil)
  }
}

@Test func closedPanelOnlyReadsStatusBarPowerWhenDirectSensorExists() async {
  let battery = CountingBattery()
  let sampler = SamplingService(
    battery: battery, smc: SensorFixture(values: ["PSTR": 15, "FNum": 0]))
  let compact = await sampler.powerSample(details: false)
  #expect(compact.systemWatts == 15)
  #expect(battery.readCount == 0)
  let detail = await sampler.powerSample(details: true)
  #expect(detail.battery?.watts == -12)
  #expect(detail.fanCount == 0)
  #expect(detail.detailsLoaded)
  #expect(battery.readCount == 1)
}

@Test func closedPanelStillReadsBatteryWhenNeededForFallback() async {
  let battery = CountingBattery()
  let sampler = SamplingService(battery: battery, smc: SensorFixture(values: [:]))
  let sample = await sampler.powerSample(details: false)
  #expect(sample.systemWatts == 12)
  #expect(sample.estimated)
  #expect(battery.readCount == 1)
}

@Test func interfaceNamesComeFromTheInjectedCounterSource() async {
  struct Interfaces: NetCounterSource {
    func counters() throws -> [InterfaceCounter] { [] }
    func names() -> [String: String] { ["en42": "Test Ethernet"] }
  }
  let sampler = SamplingService(network: Interfaces())
  #expect(await sampler.interfaceNames() == ["en42": "Test Ethernet"])
}

@Test func fractionalFanCountIsUnknownToBothMonitoringAndControl() async {
  let source = SensorFixture(values: ["FNum": 1.5])
  let sample = await SamplingService(battery: CountingBattery(), smc: source).powerSample(
    details: true)
  #expect(sample.fanCount == nil)
  #expect(sample.fans.isEmpty)
  #expect(throws: HardwareError.self) { try FanSMCHardware(source: source).fans() }
}

@Test func fanReadersAgreeOnLegacyModesAndRejectFractionalModes() async throws {
  let source = SensorFixture(values: [
    "FNum": 2, "F0Ac": 0, "F0Mn": 1200, "F0Mx": 6000, "F0Md": 3,
    "F1Ac": 2400, "F1Mn": 1100, "F1Mx": 5500, "F1md": 1.5, "F1Md": 1,
  ])
  let sample = await SamplingService(battery: CountingBattery(), smc: source).powerSample(
    details: true)
  #expect(sample.fans == (try FanSMCHardware(source: source).fans()))
  #expect(sample.fans.map(\.mode) == [3, nil])
  #expect(sample.fans.first?.current == 0)
}

@Test func monitoringKeepsHealthyFansWhenAnotherHasInvertedLimits() async {
  let source = SensorFixture(values: [
    "FNum": 2, "F0Ac": 2000, "F0Mn": 3000, "F0Mx": 1000,
    "F1Ac": 2300, "F1Mn": 1000, "F1Mx": 5000,
  ])
  let sample = await SamplingService(battery: CountingBattery(), smc: source).powerSample(
    details: true)
  #expect(sample.fanCount == 2)
  #expect(sample.fans.map(\.id) == [1])
  #expect(throws: HardwareError.self) { try FanSMCHardware(source: source).fans() }
}
