import FlowattCore
import Foundation
import Testing

@testable import FlowattPlatform

/// NSLock serializes updates to the fixture's readings, injected failures and write history.
private final class FakeSMC: SMCWriteSource, @unchecked Sendable {
  private let lock = NSLock()
  private var readings: [String: SMCReading]
  private var readFailures: [String: any Error]
  private var writeFailures: [String: any Error]
  private var frozenWrites: Set<String>
  private var writes: [(key: String, value: Double)] = []

  init(
    readings: [String: SMCReading], readFailures: [String: any Error] = [:],
    writeFailures: [String: any Error] = [:], frozenWrites: Set<String> = []
  ) {
    self.readings = readings
    self.readFailures = readFailures
    self.writeFailures = writeFailures
    self.frozenWrites = frozenWrites
  }

  func read(_ key: String) throws -> SMCReading {
    try lock.withLock {
      if let failure = readFailures[key] { throw failure }
      guard let reading = readings[key] else {
        throw SMCKeyError(key: key, result: 0xE000_02F0)
      }
      return reading
    }
  }

  func write(_ key: String, value: Double) throws {
    try lock.withLock {
      if let failure = writeFailures[key] { throw failure }
      writes.append((key, value))
      guard !frozenWrites.contains(key), let current = readings[key],
        let bytes = SMCCodec.encode(value, type: current.type)
      else { return }
      readings[key] = SMCReading(key: key, type: current.type, bytes: bytes)
    }
  }

  var recordedWrites: [(key: String, value: Double)] { lock.withLock { writes } }
}

private func reading(_ key: String, _ value: Double, type: String = "flt ") -> SMCReading {
  SMCReading(key: key, type: type, bytes: SMCCodec.encode(value, type: type) ?? [])
}
private func ui8(_ key: String, _ value: UInt8) -> SMCReading {
  SMCReading(key: key, type: "ui8 ", bytes: [value])
}

/// A two-fan MacBookPro18,3 shaped fixture: max 6000 RPM, automatic target 1200 RPM.
private func fanFixture(
  count: Int, current: Double = 2000, maximum: Double = 6000, mode: UInt8 = 0,
  target: Double = 1200, modeKey: String = "md"
) -> [String: SMCReading] {
  var fixture: [String: SMCReading] = ["FNum": reading("FNum", Double(count))]
  for id in 0..<count {
    fixture["F\(id)Ac"] = reading("F\(id)Ac", current)
    fixture["F\(id)Mn"] = reading("F\(id)Mn", 1200)
    fixture["F\(id)Mx"] = reading("F\(id)Mx", maximum)
    fixture["F\(id)Tg"] = reading("F\(id)Tg", target, type: "fpe2")
    fixture["F\(id)\(modeKey)"] = ui8("F\(id)\(modeKey)", mode)
  }
  return fixture
}

private func thrownMessage(_ operation: () throws -> Void) -> String? {
  do {
    try operation()
    return nil
  } catch { return error.localizedDescription }
}

@Test func restoreSkipsAbsentFtstAndWritesAutomaticMode() throws {
  let fake = FakeSMC(readings: fanFixture(count: 1, mode: 1))
  try FanSMCHardware(source: fake).restoreAutomatic()
  #expect(fake.recordedWrites.map(\.key) == ["F0md"])
  #expect(fake.recordedWrites.first?.value == 0)
}

@Test func restoreCountsAnFtstReadFailureAsUnconfirmed() {
  var fixture = fanFixture(count: 1, mode: 0)
  fixture["Ftst"] = ui8("Ftst", 1)
  let fake = FakeSMC(
    readings: fixture, readFailures: ["Ftst": HardwareError("SMC Ftst：0xe00002bc")])
  let message = thrownMessage { try FanSMCHardware(source: fake).restoreAutomatic() }
  #expect(message?.contains("Ftst") == true)
  #expect(message?.contains("0xe00002bc") == true)
}

@Test func restoreClearsAReadableFtstAndConfirmsTheReadback() throws {
  var fixture = fanFixture(count: 1, mode: 0)
  fixture["Ftst"] = ui8("Ftst", 1)
  let fake = FakeSMC(readings: fixture)
  try FanSMCHardware(source: fake).restoreAutomatic()
  #expect(fake.recordedWrites.map(\.key) == ["Ftst"])
  #expect(fake.recordedWrites.first?.value == 0)
}

@Test func restoreReportsAnFtstWriteFailure() {
  var fixture = fanFixture(count: 1, mode: 0)
  fixture["Ftst"] = ui8("Ftst", 1)
  let fake = FakeSMC(
    readings: fixture, writeFailures: ["Ftst": HardwareError("写入 Ftst 失败：0xe00002bc")])
  let message = thrownMessage { try FanSMCHardware(source: fake).restoreAutomatic() }
  #expect(message?.contains("写入 Ftst 失败") == true)
}

@Test func partialFanFailureStillRestoresTheRemainingFans() {
  let fake = FakeSMC(
    readings: fanFixture(count: 2, mode: 1),
    writeFailures: ["F1md": HardwareError("写入 F1md 失败：0xe00002bc")])
  let message = thrownMessage { try FanSMCHardware(source: fake).restoreAutomatic() }
  #expect(message?.contains("写入 F1md 失败") == true)
  #expect(message?.contains("风扇 2 自动模式尚未确认") == true)
  #expect(fake.recordedWrites.map(\.key) == ["F0md"])
}

@Test func restoreReportsReadbackMismatch() {
  let fake = FakeSMC(readings: fanFixture(count: 1, mode: 1), frozenWrites: ["F0md"])
  let message = thrownMessage { try FanSMCHardware(source: fake).restoreAutomatic() }
  #expect(message?.contains("风扇 1 自动模式尚未确认") == true)
}

@Test func zeroFansRestoresAndCannotAttemptMaximum() throws {
  let fake = FakeSMC(readings: fanFixture(count: 0))
  let hardware = FanSMCHardware(source: fake)
  try hardware.restoreAutomatic()
  #expect(try hardware.fans().isEmpty)
  #expect(fake.recordedWrites.isEmpty)
  let message = thrownMessage { try hardware.attemptMaximum() }
  #expect(message?.contains("此机型没有风扇") == true)
  #expect(throws: UnsupportedFanHardware.noFans) { try hardware.attemptMaximum() }
}

@Test(arguments: [true, false])
func missingOrMalformedTargetOnSecondFanFailsPreflightWithoutAnyWrite(missing: Bool) {
  var fixture = fanFixture(count: 2)
  fixture["F1Tg"] = missing ? nil : SMCReading(key: "F1Tg", type: "fpe2", bytes: [1])
  let fake = FakeSMC(readings: fixture)
  #expect(throws: UnsupportedFanHardware.unsupportedInterface) {
    try FanSMCHardware(source: fake).attemptMaximum()
  }
  #expect(fake.recordedWrites.isEmpty)
}

@Test func attemptMaximumWritesEachFansOwnMaximumThenVerifies() throws {
  let fake = FakeSMC(readings: fanFixture(count: 1))
  let hardware = FanSMCHardware(source: fake)
  try hardware.attemptMaximum()
  #expect(fake.recordedWrites.map(\.key) == ["F0Tg", "F0md"])
  #expect(fake.recordedWrites.first?.value == 6000)
  #expect(try hardware.verifyMaximum())
}

@Test func attemptMaximumKeepsWriteErrorAndAttemptsTheFtstUnlockOnce() {
  var fixture = fanFixture(count: 1)
  fixture["Ftst"] = ui8("Ftst", 0)
  let fake = FakeSMC(
    readings: fixture, writeFailures: ["F0Tg": HardwareError("写入 F0Tg 失败：0xe00002bc")])
  let message = thrownMessage { try FanSMCHardware(source: fake).attemptMaximum() }
  #expect(message?.contains("写入 F0Tg 失败") == true)
  #expect(fake.recordedWrites.map(\.key) == ["Ftst"])
  #expect(fake.recordedWrites.first?.value == 1)
}

@Test func verifyMaximumDetectsModeAndTargetDrift() throws {
  let modeDrift = FakeSMC(readings: fanFixture(count: 1, mode: 0))
  #expect(try FanSMCHardware(source: modeDrift).verifyMaximum() == false)
  let targetDrift = FakeSMC(readings: fanFixture(count: 1, mode: 1, target: 5000))
  #expect(try FanSMCHardware(source: targetDrift).verifyMaximum() == false)
}

@Test func modeReadFailureDoesNotFallBackToTheLegacyKey() {
  let fixture = fanFixture(count: 1, mode: 1, modeKey: "Md")
  let fake = FakeSMC(
    readings: fixture, readFailures: ["F0md": HardwareError("SMC F0md：0xe00002bc")])
  let message = thrownMessage { try FanSMCHardware(source: fake).restoreAutomatic() }
  #expect(message?.contains("SMC F0md：0xe00002bc") == true)
  #expect(fake.recordedWrites.isEmpty)
}

@Test func absentModeFallsBackToTheLegacyKey() throws {
  var fixture = fanFixture(count: 1, mode: 0)
  fixture.removeValue(forKey: "F0md")
  fixture["F0Md"] = ui8("F0Md", 1)
  let fake = FakeSMC(readings: fixture)
  try FanSMCHardware(source: fake).restoreAutomatic()
  #expect(fake.recordedWrites.map(\.key) == ["F0Md"])
}

@Test func fansIgnoreAnOutOfRangeModeInsteadOfTrapping() throws {
  var fixture = fanFixture(count: 1)
  fixture["F0md"] = reading("F0md", 1e30)
  let fans = try FanSMCHardware(source: FakeSMC(readings: fixture)).fans()
  #expect(fans.count == 1)
  #expect(fans.first?.mode == nil)
}

@Test func writesRequireAnAuthorizedHelperButReadsDoNot() throws {
  let fake = FakeSMC(readings: fanFixture(count: 1))
  let hardware = FanSMCHardware(source: fake, canWrite: { false })
  #expect(try hardware.fans().count == 1)
  #expect(
    thrownMessage { try hardware.attemptMaximum() }?.contains("风扇写入需要已授权的 helper") == true)
  #expect(
    thrownMessage { try hardware.restoreAutomatic() }?.contains("风扇写入需要已授权的 helper")
      == true)
}

@Test func smcKeyErrorKeepsThePreviousMessagesAndDetectsMissingKeys() {
  #expect(SMCKeyError(key: "Ftst", result: nil).localizedDescription == "SMC Ftst 不可用")
  #expect(SMCKeyError(key: "Ftst", result: 0xE000_02F0).isMissing)
  let failure = SMCKeyError(key: "Ftst", result: 0xE000_02BC)
  #expect(!failure.isMissing)
  #expect(failure.localizedDescription == "SMC Ftst：0xe00002bc")
}
