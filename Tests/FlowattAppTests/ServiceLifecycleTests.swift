import FlowattCore
import Foundation
import ServiceManagement
import Testing

@testable import Flowatt

@MainActor private final class FakeLoginService: LoginItemService {
  var status: SMAppService.Status = .notRegistered
  var registrationResult: SMAppService.Status = .enabled
  var fails = false
  var registrations = 0
  var removals = 0
  var settingsOpened = 0
  func register() throws {
    registrations += 1
    if fails { throw CocoaError(.fileWriteNoPermission) }
    status = registrationResult
  }
  func unregister() async throws {
    removals += 1
    if fails { throw CocoaError(.fileWriteNoPermission) }
    status = .notRegistered
  }
  func openSettings() { settingsOpened += 1 }
}

@MainActor private final class FakeHelper: FanHelperClient {
  var registrationStatus: SMAppService.Status = .enabled
  var hasCertificate = true
  var registrationResult: SMAppService.Status = .requiresApproval
  var registrations = 0
  var settingsOpened = 0
  var maximumRequests: [Double] = []
  var restores = 0
  var state = FanControlStatus()
  var holdMaximum = false
  var holdRestore = false
  var failRestore = false
  var maximumResult: FanControlStatus?
  var statusError: (any Error)?
  var unregisterError: (any Error)?
  var maximumReply: CheckedContinuation<FanControlStatus, any Error>?
  var restoreReply: CheckedContinuation<FanControlStatus, any Error>?
  func register() throws {
    registrations += 1
    registrationStatus = registrationResult
  }
  func unregister() async throws {
    if let unregisterError { throw unregisterError }
    _ = try await restore()
    registrationStatus = .notRegistered
  }
  func openSettings() { settingsOpened += 1 }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    maximumRequests.append(duration)
    if holdMaximum { return try await withCheckedThrowingContinuation { maximumReply = $0 } }
    if let maximumResult { return maximumResult }
    state.phase = .enabling
    return state
  }
  func renewMaximum(duration: Double) async throws -> FanControlStatus { state }
  func restore() async throws -> FanControlStatus {
    restores += 1
    if failRestore { throw CocoaError(.fileReadUnknown) }
    if holdRestore { return try await withCheckedThrowingContinuation { restoreReply = $0 } }
    state = FanControlStatus()
    return state
  }
  func status() async throws -> FanControlStatus {
    if let statusError { throw statusError }
    return state
  }
  func disconnect() {}
}

@MainActor private func eventually(_ condition: () -> Bool) async {
  let deadline = ContinuousClock.now + .seconds(2)
  while !condition() && ContinuousClock.now < deadline {
    try? await Task.sleep(for: .milliseconds(1))
  }
  #expect(condition())
}

@Test @MainActor func loginReflectsRegistrationAndExternalChanges() async {
  let service = FakeLoginService()
  let login = LoginItemController(service: service)
  await login.setEnabled(true)
  #expect(login.status == .enabled)
  await login.setEnabled(true)
  #expect(service.registrations == 1)
  service.status = .requiresApproval
  login.refresh()
  #expect(login.isRegistered)
  await login.setEnabled(true)
  #expect(service.settingsOpened == 1)
  #expect(service.registrations == 1)
  await login.setEnabled(false)
  #expect(login.status == .notRegistered)
  #expect(service.removals == 1)
}

@Test @MainActor func loginPendingAndFailureKeepActualSystemState() async {
  let service = FakeLoginService()
  service.registrationResult = .requiresApproval
  let login = LoginItemController(service: service)
  await login.setEnabled(true)
  #expect(login.status == .requiresApproval)
  #expect(service.settingsOpened == 1)
  service.fails = true
  await login.setEnabled(false)
  #expect(login.isRegistered)
  #expect(login.error != nil)
  #expect(!login.isBusy)
  service.fails = false
  await login.setEnabled(false)
  #expect(login.error == nil)
  #expect(!login.isRegistered)
}

@Test @MainActor func monitoringBuildNeverRegistersOrWritesFans() {
  let helper = FakeHelper()
  helper.hasCertificate = false
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  #expect(helper.registrations == 0)
  #expect(helper.maximumRequests.isEmpty)
  #expect(!fan.isOn)
  #expect(fan.error != nil)
}

@Test @MainActor func approvalContinuesOnlyExplicitPendingRequest() async {
  let helper = FakeHelper()
  helper.registrationStatus = .notRegistered
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 1800)
  #expect(fan.waitingForApproval)
  #expect(fan.status.phase == .automatic)
  #expect(helper.maximumRequests.isEmpty)
  #expect(helper.settingsOpened == 1)
  helper.registrationStatus = .enabled
  fan.refresh()
  fan.refresh()
  await eventually { !helper.maximumRequests.isEmpty }
  #expect(helper.maximumRequests == [1800])
  #expect(!fan.waitingForApproval)
  await fan.terminate()
}

@Test @MainActor func cancellingApprovalDoesNotEnableLater() {
  let helper = FakeHelper()
  helper.registrationStatus = .notRegistered
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  fan.stop()
  helper.registrationStatus = .enabled
  fan.refresh()
  #expect(helper.maximumRequests.isEmpty)
  #expect(!fan.isOn)
}

@Test @MainActor func expiredApprovalCannotEnableLater() {
  let helper = FakeHelper()
  helper.registrationStatus = .notRegistered
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  helper.registrationStatus = .enabled
  fan.refresh(now: ProcessInfo.processInfo.systemUptime + 301)
  #expect(!fan.isOn)
  #expect(fan.error != nil)
  #expect(helper.maximumRequests.isEmpty)
}

@Test @MainActor func alreadyApprovedRegistrationStartsWithoutAnotherClick() async {
  let helper = FakeHelper()
  helper.registrationStatus = .notRegistered
  helper.registrationResult = .enabled
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { !helper.maximumRequests.isEmpty }
  #expect(helper.maximumRequests == [900])
  #expect(helper.settingsOpened == 0)
  #expect(!fan.waitingForApproval)
  await fan.terminate()
}

@Test @MainActor func quittingClearsPendingIntentAndRelaunchNeverEnables() async {
  let helper = FakeHelper()
  helper.registrationStatus = .notRegistered
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await fan.terminate()
  helper.registrationStatus = .enabled
  fan.refresh()
  let relaunched = FanControlModel(helper: helper)
  relaunched.refresh()
  #expect(helper.maximumRequests.isEmpty)
  #expect(!fan.waitingForApproval)
  #expect(!relaunched.isOn)
}

@Test @MainActor func startupRestoreBlocksEnablingUntilConfirmed() async {
  let helper = FakeHelper()
  helper.holdRestore = true
  let fan = FanControlModel(helper: helper)
  fan.stop()
  fan.setEnabled(true, duration: 900)
  #expect(helper.maximumRequests.isEmpty)
  #expect(fan.isBusy)
  await eventually { helper.restoreReply != nil }
  helper.restoreReply?.resume(returning: FanControlStatus())
  helper.restoreReply = nil
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .automatic)
}

@Test @MainActor func lateMaximumReplyCannotOverwriteRestore() async {
  let helper = FakeHelper()
  helper.holdMaximum = true
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { helper.maximumReply != nil }
  fan.stop()
  await eventually { !fan.isBusy }
  var stale = FanControlStatus()
  stale.phase = .maximum
  helper.maximumReply?.resume(returning: stale)
  helper.maximumReply = nil
  await Task.yield()
  #expect(fan.status.phase == .automatic)
  #expect(!fan.isOn)
}

@Test @MainActor func immediateCancellationDoesNotSendQueuedMaximumRequest() async {
  let helper = FakeHelper()
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  // Cancel before the new task gets its first MainActor turn.
  fan.stop()
  await eventually { !fan.isBusy }
  #expect(helper.maximumRequests.isEmpty)
  #expect(fan.status.phase == .automatic)
}

@Test @MainActor func failedRestoreStaysUnconfirmedUntilHelperRecovers() async {
  let helper = FakeHelper()
  helper.failRestore = true
  let fan = FanControlModel(helper: helper)
  fan.stop()
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .restoring)
  #expect(fan.error != nil)
  fan.setEnabled(true, duration: 900)
  #expect(helper.maximumRequests.isEmpty)
  helper.failRestore = false
  await fan.checkRecovery()
  #expect(fan.status.phase == .automatic)
  #expect(fan.error == nil)
}

// MARK: - Rejection, revoked registration and unconfirmed restore (P2-3/P2-4/P2-5)

@Test @MainActor func rejectedMaximumRequestSurfacesTheHelperMessage() async {
  let helper = FakeHelper()
  var rejected = FanControlStatus()
  rejected.message = "另一个 Flowatt 连接正在控制风扇"
  helper.maximumResult = rejected
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { fan.error != nil }
  #expect(fan.error == "另一个 Flowatt 连接正在控制风扇")
  #expect(fan.status.phase == .automatic)
  #expect(!fan.isOn)
}

@Test @MainActor func defaultRejectionMessageFallsBackToAnActionableError() async {
  let helper = FakeHelper()
  helper.maximumResult = FanControlStatus()
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { fan.error != nil }
  #expect(fan.error == "风扇控制请求未被接受，请稍后重试。")
  #expect(!fan.isOn)
}

@Test @MainActor func revokedRegistrationFallsBackAndAllowsReauthorization() async {
  let helper = FakeHelper()
  var forced = FanControlStatus()
  forced.phase = .maximum
  helper.maximumResult = forced
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { fan.status.phase == .maximum }
  #expect(fan.isOn)

  // The user switches the helper off in System Settings → 登录项与扩展.
  helper.registrationStatus = .notRegistered
  fan.refresh()
  #expect(fan.status.phase == .restoring)
  #expect(fan.error != nil)
  #expect(!fan.isOn)

  // The helper is gone, so recovery stays unconfirmed instead of claiming automatic mode.
  helper.statusError = CocoaError(.fileReadUnknown)
  await fan.checkRecovery()
  #expect(fan.status.phase == .restoring)
  #expect(fan.error != nil)

  // The freed switch can go through registration again; approval starts a fresh request.
  fan.setEnabled(true, duration: 900)
  #expect(helper.registrations == 1)
  #expect(fan.waitingForApproval)
  helper.registrationStatus = .enabled
  fan.refresh()
  await eventually { helper.maximumRequests.count == 2 }
  #expect(!fan.waitingForApproval)
  await fan.terminate()
}

@Test @MainActor func revokedRegistrationStillConfirmsWhenTheHelperIsReachable() async {
  let helper = FakeHelper()
  var forced = FanControlStatus()
  forced.phase = .maximum
  helper.maximumResult = forced
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { fan.status.phase == .maximum }
  helper.registrationStatus = .notRegistered
  fan.refresh()
  #expect(fan.status.phase == .restoring)

  helper.state = FanControlStatus()
  await fan.checkRecovery()
  #expect(fan.status.phase == .automatic)
  #expect(fan.error == nil)
  #expect(!fan.isOn)
  await fan.terminate()
}

@Test @MainActor func unreachableHelperKeepsTheUnconfirmedRestoreVisible() async {
  let helper = FakeHelper()
  helper.failRestore = true
  let fan = FanControlModel(helper: helper)
  fan.stop()
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .restoring)
  let unconfirmed = fan.error
  #expect(unconfirmed != nil)

  helper.statusError = CocoaError(.fileReadUnknown)
  await fan.checkRecovery()
  // A failed confirmation must never claim automatic mode, and the error is not churned.
  #expect(fan.status.phase == .restoring)
  #expect(fan.error == unconfirmed)
}

@Test @MainActor func failedRemovalOfAnIdleHelperDoesNotClaimForcedFans() async {
  let helper = FakeHelper()
  helper.unregisterError = CocoaError(.fileWriteUnknown)
  let fan = FanControlModel(helper: helper)
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .automatic)
  #expect(fan.error != nil)
  #expect(!fan.isOn)
}
