import Foundation
import Testing

@testable import FlowattCore

/// NSLock protects the simulated hardware for both the test task and controller actor.
private final class FakeFans: FanHardware, @unchecked Sendable {
  private let lock = NSLock()
  private var forced = false
  private var failRestore = false
  private var failEnable = false
  private var unsupported: UnsupportedFanHardware?
  private var slow = false
  private var restores = 0
  func configure(
    restoreFails: Bool = false, enableFails: Bool = false, slow: Bool = false,
    unsupported: UnsupportedFanHardware? = nil
  ) {
    lock.withLock {
      failRestore = restoreFails
      failEnable = enableFails
      self.slow = slow
      self.unsupported = unsupported
    }
  }
  func fans() throws -> [FanSample] {
    lock.withLock {
      [
        .init(
          id: 0, current: slow ? 1000 : 6000, minimum: 1000, maximum: 6000, mode: forced ? 1 : 0)
      ]
    }
  }
  func attemptMaximum() throws {
    try lock.withLock {
      forced = true  // even a failed operation may have partially changed hardware.
      if let unsupported { throw unsupported }
      if failEnable { throw CocoaError(.fileWriteUnknown) }
    }
  }
  func verifyMaximum() throws -> Bool { lock.withLock { forced } }
  func restoreAutomatic() throws {
    try lock.withLock {
      restores += 1
      if failRestore { throw CocoaError(.fileWriteUnknown) }
      forced = false
    }
  }
  var isForced: Bool { lock.withLock { forced } }
  var restoreCount: Int { lock.withLock { restores } }
}

@Test func leaseExpiryRestoresWithoutClient() async {
  let hardware = FakeFans()
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  #expect(await controller.tick(now: 1).phase == .maximum)
  #expect(hardware.isForced)
  #expect(await controller.tick(now: 15).phase == .automatic)
  #expect(!hardware.isForced)
}

@Test func renewalDoesNotExtendUserDeadline() async {
  let hardware = FakeFans()
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 900, now: 0)
  _ = await controller.tick(now: 1)
  for tick in stride(from: 5, through: 900, by: 5) {
    _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 900, now: Double(tick))
    _ = await controller.tick(now: Double(tick))
  }
  #expect(await controller.readStatus().phase == .automatic)
  #expect(!hardware.isForced)
}

@Test func disconnectOwnershipAndExplicitRestore() async {
  let hardware = FakeFans()
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  await controller.disconnected(owner: UUID())
  #expect(hardware.isForced)
  await controller.disconnected(owner: owner)
  #expect(!hardware.isForced)
  #expect(await controller.restoreAutomatic().phase == .automatic)
}

@Test func partialEnableFailureAlwaysRollsBack() async {
  let hardware = FakeFans()
  hardware.configure(enableFails: true)
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 0)
  #expect(await controller.tick(now: 1).phase == .enabling)
  #expect(hardware.isForced)
  #expect(await controller.tick(now: 10).phase == .failed)
  #expect(!hardware.isForced)
}

@Test(arguments: [UnsupportedFanHardware.noFans, .unsupportedInterface])
func unsupportedHardwareRollsBackOnFirstTick(_ failure: UnsupportedFanHardware) async {
  let hardware = FakeFans()
  hardware.configure(unsupported: failure)
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 0)
  let rejected = await controller.tick(now: 1)
  #expect(rejected.phase == .failed)
  #expect(rejected.message == failure.localizedDescription)
  #expect(!hardware.isForced)
  #expect(await controller.restoreIfActive().phase == .failed)
  #expect(hardware.restoreCount == 1)
}

@Test func powerEventsRestoreAnActiveOwnerAndLeaveAnIdleControllerAlone() async {
  let hardware = FakeFans()
  hardware.configure(restoreFails: true)
  let controller = FanController(hardware: hardware)
  #expect(await controller.restoreIfActive().isAutomatic)
  #expect(hardware.restoreCount == 0)
  hardware.configure()
  _ = await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 0)
  #expect(await controller.tick(now: 0).isForced)
  #expect(await controller.restoreIfActive().isAutomatic)
  #expect(await controller.restoreIfActive().isAutomatic)
  #expect(hardware.restoreCount == 1)
  #expect(!hardware.isForced)
}

@Test func startupRestoreFailureRemainsQueryableAndActivatesWatchdogUntilRecovered() async {
  let hardware = FakeFans()
  hardware.configure(restoreFails: true)
  let (changes, events) = AsyncStream<FanPhase>.makeStream()
  let controller = FanController(hardware: hardware, phaseChanged: { events.yield($0.phase) })
  #expect(await controller.restoreAutomatic().phase == .restoring)
  #expect(await controller.readStatus().phase == .restoring)
  #expect(
    await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 0).phase
      == .restoring)
  #expect(await controller.restoreIfActive().phase == .restoring)
  hardware.configure()
  #expect(await controller.tick(now: 1).isAutomatic)
  #expect(await controller.restoreIfActive().isAutomatic)
  events.finish()
  var phases: [FanPhase] = []
  for await phase in changes { phases.append(phase) }
  #expect(phases == [.restoring, .automatic])
  #expect(hardware.restoreCount == 3)
}

@Test func watchdogRunsForStartupRecoveryAndOwnersAndCancelsItsIdleDeadline() async throws {
  let (deadlines, requests) = AsyncStream<CheckedContinuation<Double, Never>>.makeStream()
  let (cancellations, cancelled) = AsyncStream<Void>.makeStream()
  let (recoveries, recovered) = AsyncStream<Void>.makeStream()
  var nextDeadline = deadlines.makeAsyncIterator()
  var cancellation = cancellations.makeAsyncIterator()
  var recovery = recoveries.makeAsyncIterator()
  let hardware = FakeFans()
  hardware.configure(restoreFails: true)
  let controller = FanController(
    hardware: hardware,
    nextWatchdogTick: {
      await withTaskCancellationHandler {
        await withCheckedContinuation { requests.yield($0) }
      } onCancel: {
        cancelled.yield(())
      }
    },
    phaseChanged: { state in
      if state.isAutomatic { recovered.yield(()) }
    })
  #expect(await controller.restoreAutomatic().phase == .restoring)
  let startup = try #require(await nextDeadline.next())
  hardware.configure()
  startup.resume(returning: 1)
  _ = try #require(await recovery.next())
  #expect(await controller.readStatus().isAutomatic)

  _ = await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 2)
  let enable = try #require(await nextDeadline.next())
  enable.resume(returning: 3)
  let lease = try #require(await nextDeadline.next())
  #expect(await controller.readStatus().phase == .maximum)
  #expect(await controller.restoreIfActive().isAutomatic)
  _ = try #require(await cancellation.next())
  lease.resume(returning: 18)
  #expect(hardware.restoreCount == 3)
  requests.finish()
  cancelled.finish()
  recovered.finish()
}

@Test func restoreFailureStaysVisibleAndRetriesAfterLease() async {
  let hardware = FakeFans()
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  hardware.configure(restoreFails: true)
  #expect(await controller.restoreAutomatic().phase == .restoring)
  _ = await controller.tick(now: 30)
  #expect(hardware.restoreCount >= 2)
  hardware.configure()
  #expect(await controller.tick(now: 31).phase == .automatic)
  #expect(!hardware.isForced)
}

@Test func slowFansTriggerHardwareRestrictionRecovery() async {
  let hardware = FakeFans()
  let owner = UUID()
  hardware.configure(slow: true)
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 10)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 20)
  #expect(await controller.tick(now: 21).phase == .failed)
  #expect(!hardware.isForced)
}

@Test func lateRenewalCannotReviveAnExpiredLease() async {
  let hardware = FakeFans()
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  #expect(
    await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 16).phase
      == .automatic)
  #expect(!hardware.isForced)
}

@Test func invalidLeaseCannotTouchHardware() async {
  let hardware = FakeFans()
  let controller = FanController(hardware: hardware)
  for lease in [Double.nan, .infinity, -1, 0, 16] {
    _ = await controller.requestMaximum(owner: UUID(), lease: lease, duration: 0, now: 0)
    #expect(await controller.tick(now: 1).phase == .automatic)
  }
  #expect(!hardware.isForced)
}

@Test func revokedConnectionCannotEnableEvenWithDelayedRPC() async {
  let hardware = FakeFans()
  let controller = FanController(hardware: hardware)
  let state = await controller.requestMaximum(
    owner: UUID(), lease: 15, duration: 0, now: 0, connectionIsValid: { false })
  #expect(state.phase == .automatic)
  #expect(await controller.tick(now: 1).phase == .automatic)
  #expect(!hardware.isForced)
}

@Test func aSecondConnectionCannotExtendTheOwnersLease() async {
  let hardware = FakeFans()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  _ = await controller.requestMaximum(owner: UUID(), lease: 15, duration: 0, now: 14)
  #expect(await controller.tick(now: 15).phase == .automatic)
  #expect(!hardware.isForced)
}

@Test func renewalAfterWatchdogRecoveryCannotRestartFans() async {
  let hardware = FakeFans()
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  #expect(await controller.tick(now: 16).phase == .automatic)
  let late = await controller.requestMaximum(
    owner: owner, lease: 15, duration: 0, now: 17, renewing: true)
  #expect(late.phase == .automatic)
  #expect(!hardware.isForced)
  // A fresh user action can explicitly start a new session.
  #expect(
    await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 18).phase
      == .enabling)
}

@Test func renewalAfterHardwareFailureCannotRestartFans() async {
  let hardware = FakeFans()
  hardware.configure(enableFails: true)
  let owner = UUID()
  let controller = FanController(hardware: hardware)
  _ = await controller.requestMaximum(owner: owner, lease: 15, duration: 0, now: 0)
  _ = await controller.tick(now: 1)
  #expect(await controller.tick(now: 10).phase == .failed)
  #expect(
    await controller.requestMaximum(
      owner: owner, lease: 15, duration: 0, now: 11, renewing: true
    ).phase == .failed)
  #expect(!hardware.isForced)
}

@Test func phaseFlagsSeparateAutomaticFailedAndForced() {
  var status = FanControlStatus()
  status.phase = .automatic
  #expect(status.isAutomatic)
  #expect(!status.isForced)

  status.phase = .failed
  #expect(!status.isAutomatic)
  #expect(!status.isForced)

  for forcedPhase: FanPhase in [.enabling, .maximum, .restoring] {
    status.phase = forcedPhase
    #expect(!status.isAutomatic)
    #expect(status.isForced)
  }
}
