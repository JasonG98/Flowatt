import FlowattCore
import Foundation
import Testing

@testable import FlowattPlatform

private struct SensorFixture: SMCReadingSource {
  let values: [String: Double]
  func read(_ key: String) throws -> SMCReading {
    guard let value = values[key], let bytes = SMCCodec.encode(value, type: "flt ") else {
      throw HardwareError("fixture: unavailable")
    }
    return SMCReading(key: key, type: "flt ", bytes: bytes)
  }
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
