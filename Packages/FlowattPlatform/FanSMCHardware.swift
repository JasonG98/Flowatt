import Darwin
import FlowattCore
import Foundation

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
    let count = try fanCount()
    return try (0..<count).map { id in
      let current = try value("F\(id)Ac")
      let minimum = try value("F\(id)Mn")
      let maximum = try value("F\(id)Mx")
      guard (0...20000).contains(current), (0...20000).contains(minimum),
        (1...20000).contains(maximum), minimum <= maximum
      else { throw HardwareError("风扇转速范围无效") }
      return FanSample(
        id: id, current: current, minimum: minimum, maximum: maximum, mode: mode(id))
    }
  }

  public func attemptMaximum() throws {
    try requireRoot()
    let fans = try fans()
    guard !fans.isEmpty else { throw HardwareError("此机型没有风扇") }
    // Preflight every fan before touching hardware. Only exact maximum is accepted.
    for fan in fans {
      let mode = try smc.read(modeKey(fan.id))
      let target = try smc.read("F\(fan.id)Tg")
      guard mode.type == "ui8 ", mode.bytes.count == 1,
        ["flt ", "fpe2"].contains(target.type),
        SMCCodec.encode(fan.maximum, type: target.type) != nil
      else { throw HardwareError("此机型的风扇接口不支持写入") }
    }
    do {
      for fan in fans {
        try smc.write("F\(fan.id)Tg", value: fan.maximum)
        try smc.write(modeKey(fan.id), value: 1)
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
      let target = try value("F\(fan.id)Tg")
      if fan.mode != 1 || abs(target - fan.maximum) > 1 { return false }
    }
    return true
  }
  public func restoreAutomatic() throws {
    try requireRoot()
    var errors: [String] = []
    var count = 0
    do { count = try fanCount() } catch { errors.append(error.localizedDescription) }
    for id in 0..<count {
      do {
        let key = try modeKey(id)
        let mode = try value(key)
        if mode != 0 && mode != 3 { try smc.write(key, value: 0) }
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
        let mode = try value(modeKey(id))
        if mode != 0 && mode != 3 { errors.append("风扇 \(id + 1) 自动模式尚未确认") }
      } catch { errors.append(error.localizedDescription) }
    }
    if !errors.isEmpty { throw HardwareError(errors.joined(separator: "；")) }
  }
  private func fanCount() throws -> Int {
    let count = try value("FNum")
    guard count.rounded() == count, (0...10).contains(count) else { throw HardwareError("风扇数量无效") }
    return Int(count)
  }
  /// Only an absent F{n}md may fall back to F{n}Md; a failed read must surface as an error.
  private func modeKey(_ id: Int) throws -> String {
    if try smc.readIfPresent("F\(id)md") != nil { return "F\(id)md" }
    return "F\(id)Md"
  }
  /// Best effort: a fan without a readable mode still reports its speeds. The bounded Int
  /// conversion keeps a corrupt SMC type from trapping the helper.
  private func mode(_ id: Int) -> Int? {
    guard let key = try? modeKey(id), let value = try? value(key), (0...3).contains(value) else {
      return nil
    }
    return Int(value)
  }
  private func value(_ key: String) throws -> Double {
    guard let value = try smc.read(key).value else { throw HardwareError("SMC \(key) 类型不支持") }
    return value
  }
  private func requireRoot() throws {
    if !canWrite() { throw HardwareError("风扇写入需要已授权的 helper") }
  }
}
