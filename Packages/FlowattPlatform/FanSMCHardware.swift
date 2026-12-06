import Darwin
import FlowattCore
import Foundation

extension SMCReadingSource {
  func fanCount() throws -> Int {
    let count = try numericValue("FNum")
    guard count.rounded() == count, (0...10).contains(count) else { throw HardwareError("风扇数量无效") }
    return Int(count)
  }

  func fanSample(id: Int) throws -> FanSample {
    let current = try numericValue("F\(id)Ac")
    let minimum = try numericValue("F\(id)Mn")
    let maximum = try numericValue("F\(id)Mx")
    guard (0...20000).contains(current), (0...20000).contains(minimum),
      (1...20000).contains(maximum), minimum <= maximum
    else { throw HardwareError("风扇转速范围无效") }
    let mode = (try? fanMode(id).value).flatMap { (0...3).contains($0) ? Int(exactly: $0) : nil }
    return FanSample(id: id, current: current, minimum: minimum, maximum: maximum, mode: mode)
  }

  fileprivate func fanMode(_ id: Int) throws -> SMCReading {
    try readIfPresent("F\(id)md") ?? read("F\(id)Md")
  }

  fileprivate func numericValue(_ key: String) throws -> Double {
    guard let value = try read(key).value else { throw HardwareError("SMC \(key) 类型不支持") }
    return value
  }
}

public final class FanSMCHardware: FanHardware, Sendable {
  private let smc: any SMCWriteSource
  private let canWrite: @Sendable () -> Bool
  public init(smc: SMCClient = SMCClient()) {
    self.smc = smc
    canWrite = { geteuid() == 0 }
  }
  init(source: any SMCWriteSource, canWrite: @escaping @Sendable () -> Bool = { true }) {
    self.smc = source
    self.canWrite = canWrite
  }
  public func fans() throws -> [FanSample] {
    try (0..<smc.fanCount()).map(smc.fanSample)
  }

  public func attemptMaximum() throws {
    try requireRoot()
    let targets: [(fan: FanSample, modeKey: String)]
    do {
      let fans = try fans()
      guard !fans.isEmpty else { throw UnsupportedFanHardware.noFans }
      targets = try fans.map { fan in
        let mode = try smc.fanMode(fan.id)
        let target = try smc.read("F\(fan.id)Tg")
        guard mode.type == "ui8 ", mode.bytes.count == 1, mode.bytes[0] <= 3,
          ["flt ", "fpe2"].contains(target.type),
          SMCCodec.encode(fan.maximum, type: target.type)?.count == target.bytes.count
        else { throw UnsupportedFanHardware.unsupportedInterface }
        return (fan, mode.key)
      }
    } catch let error as SMCKeyError where error.isMissing {
      throw UnsupportedFanHardware.unsupportedInterface
    }
    do {
      for (fan, modeKey) in targets {
        try smc.write("F\(fan.id)Tg", value: fan.maximum)
        try smc.write(modeKey, value: 1)
      }
    } catch {
      // One bounded unlock attempt; the original write error remains the reported failure and
      // the caller keeps retrying within the bounded enable window.
      if let unlock = try? smc.readIfPresent("Ftst"), unlock.type == "ui8 ",
        unlock.bytes.count == 1
      {
        try? smc.write("Ftst", value: 1)
      }
      throw error
    }
  }
  public func verifyMaximum() throws -> Bool {
    let fans = try fans()
    guard !fans.isEmpty else { return false }
    for fan in fans {
      let target = try smc.numericValue("F\(fan.id)Tg")
      if fan.mode != 1 || abs(target - fan.maximum) > 1 { return false }
    }
    return true
  }
  public func restoreAutomatic() throws {
    try requireRoot()
    var errors: [String] = []
    var count = 0
    do { count = try smc.fanCount() } catch { errors.append(error.localizedDescription) }
    for id in 0..<count {
      do {
        let reading = try smc.fanMode(id)
        guard let mode = reading.value else { throw HardwareError("SMC \(reading.key) 类型不支持") }
        if mode != 0 && mode != 3 { try smc.write(reading.key, value: 0) }
      } catch { errors.append(error.localizedDescription) }
    }
    // An absent Ftst is fine; a failed read leaves the unlock flag unknown, so restoration
    // must stay unconfirmed instead of reporting success.
    do {
      if let unlock = try smc.readIfPresent("Ftst") {
        if unlock.value != 0 {
          try smc.write("Ftst", value: 0)
          if try smc.read("Ftst").value != 0 { errors.append("Ftst 自动控制尚未确认") }
        }
      }
    } catch { errors.append(error.localizedDescription) }
    for id in 0..<count {
      do {
        let mode = try smc.fanMode(id).value
        if mode != 0 && mode != 3 { errors.append("风扇 \(id + 1) 自动模式尚未确认") }
      } catch { errors.append(error.localizedDescription) }
    }
    if !errors.isEmpty { throw HardwareError(errors.joined(separator: "；")) }
  }
  private func requireRoot() throws {
    if !canWrite() { throw HardwareError("风扇写入需要已授权的 helper") }
  }
}
