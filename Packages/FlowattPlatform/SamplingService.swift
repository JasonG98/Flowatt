import FlowattCore
import Foundation

public actor SamplingService {
  private let network: any NetCounterSource
  private let battery: any BatterySource
  private let smc: any SMCReadingSource
  private var rates = RateCalculator()
  private var selectedInterface = ""
  public init(
    network: any NetCounterSource = NetworkSource(),
    battery: any BatterySource = SmartBatterySource(), smc: any SMCReadingSource = SMCClient()
  ) {
    self.network = network
    self.battery = battery
    self.smc = smc
  }
  public func reset() { rates.reset() }
  public func networkSample(interface: String) throws -> NetworkSample {
    if selectedInterface != interface {
      rates.reset()
      selectedInterface = interface
    }
    let all = try network.counters()
    let selected = interface.isEmpty ? all : all.filter { $0.name == interface }
    return rates.sample(selected, at: ProcessInfo.processInfo.systemUptime)
  }
  public func interfaceNames() -> [String: String] { network.names() }
  public func powerSample(details: Bool) -> PowerSample {
    var sample = PowerSample()
    let direct = read("PSTR", range: 0.01...500)
    if !details, let direct {
      sample.systemWatts = direct
      sample.source = "SMC · PSTR"
      return sample
    }
    let rawBattery = try? battery.sample()
    sample.battery = rawBattery?.battery
    sample.dcInWatts = read("PDTR", range: 0...500) ?? rawBattery?.dcIn
    if sample.battery?.externalConnected == false { sample.dcInWatts = nil }
    let power = PowerMath.system(
      direct: direct, dcIn: sample.dcInWatts,
      battery: sample.battery?.watts, external: sample.battery?.externalConnected ?? false)
    sample.systemWatts = power.watts
    sample.estimated = power.estimated
    sample.source =
      direct != nil ? "SMC · PSTR" : (power.watts != nil ? "根据电源与电池功率估算" : "此机型暂未提供可用功耗数据")
    if details {
      sample.detailsLoaded = true
      sample.fanCount = try? smc.fanCount()
      if let count = sample.fanCount {
        sample.fans = (0..<count).compactMap { try? smc.fanSample(id: $0) }
      }
      sample.temperature =
        ["Tp0P", "Tp01", "TC0P"].lazy.compactMap { self.read($0, range: 1...120) }.first
    }
    return sample
  }
  private func read(_ key: String, range: ClosedRange<Double>) -> Double? {
    guard let value = try? smc.read(key).value, range.contains(value) else { return nil }
    return value
  }
}
