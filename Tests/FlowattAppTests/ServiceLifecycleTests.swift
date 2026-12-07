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
  var maximumError: (any Error)?
  var statusError: (any Error)?
  var unregisterError: (any Error)?
  var removalPermissions: [Bool] = []
  var removalResult = HelperRemoval.restored(FanControlStatus())
  var renewalResult: FanControlStatus?
  var renewals: [Double] = []
  var statusReads = 0
  var maximumReply: CheckedContinuation<FanControlStatus, any Error>?
  var restoreReply: CheckedContinuation<FanControlStatus, any Error>?
  func register() throws {
    registrations += 1
    registrationStatus = registrationResult
  }
  func unregister(allowUnreachable: Bool) async throws -> HelperRemoval {
    removalPermissions.append(allowUnreachable)
    if let unregisterError { throw unregisterError }
    registrationStatus = .notRegistered
    return removalResult
  }
  func openSettings() { settingsOpened += 1 }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    maximumRequests.append(duration)
    if let maximumError { throw maximumError }
    if holdMaximum { return try await withCheckedThrowingContinuation { maximumReply = $0 } }
    if let maximumResult { return maximumResult }
    state.phase = .enabling
    return state
  }
  func renewMaximum(duration: Double) async throws -> FanControlStatus {
    renewals.append(duration)
    return renewalResult ?? state
  }
  func restore() async throws -> FanControlStatus {
    restores += 1
    if failRestore { throw CocoaError(.fileReadUnknown) }
    if holdRestore { return try await withCheckedThrowingContinuation { restoreReply = $0 } }
    state = FanControlStatus()
    return state
  }
  func status() async throws -> FanControlStatus {
    statusReads += 1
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

@Test @MainActor func renewalAppliesTheSingleRPCResultAndStopsOnLeaseExpiry() async {
  let helper = FakeHelper()
  helper.renewalResult = FanControlStatus()
  let fan = FanControlModel(helper: helper, waitForRenewal: {})
  fan.setEnabled(true, duration: 1800)
  await eventually { !helper.renewals.isEmpty && fan.status.isAutomatic }
  #expect(helper.maximumRequests == [1800])
  #expect(helper.renewals == [1800])
  #expect(helper.statusReads == 0)
  #expect(!fan.isOn)
}

@Test @MainActor func unreachableLaunchProbeAllowsIdleRemovalWithoutClaimingRecovery() async {
  let helper = FakeHelper()
  helper.failRestore = true
  helper.removalResult = .unreachable
  let fan = FanControlModel(helper: helper)
  fan.stop()
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .restoring)
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(helper.removalPermissions == [true])
  #expect(fan.registrationStatus == .notRegistered)
  #expect(!fan.status.isAutomatic)
  #expect(!fan.isOn)
  #expect(fan.error?.contains("未经确认") == true)
  await fan.checkRecovery()
  #expect(helper.statusReads == 0)
}

@Test @MainActor func incompatiblePreflightNeverSentMaximumAndAllowsIdleRemoval() async {
  let helper = FakeHelper()
  helper.maximumError = MaximumRequestNotSent(cause: HelperConnectionError.incompatibleVersion)
  helper.removalResult = .unreachable
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { !fan.isBusy }
  #expect(fan.error == HelperConnectionError.incompatibleVersion.localizedDescription)
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(helper.removalPermissions == [true])
  #expect(fan.registrationStatus == .notRegistered)
  #expect(!fan.status.isAutomatic)
}

@Test @MainActor func forcedSessionContinuesToRequireVerifiedRemovalAfterDisconnection() async {
  let helper = FakeHelper()
  var forced = FanControlStatus()
  forced.phase = .maximum
  helper.maximumResult = forced
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  await eventually { fan.status.phase == .maximum }
  helper.unregisterError = HelperConnectionError.unavailable
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .restoring)
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(helper.removalPermissions == [false, false])
  #expect(fan.registrationStatus == .enabled)
}

@Test @MainActor func relaunchScriptWaitsForExitThenOpensBundle() {
  let script = FanControlModel.relaunchScript
  // The old PID must be gone before the new instance starts, or the helper's dynamic
  // signature check sees disk != running and rejects every XPC connection (-67034).
  #expect(script.contains("kill -0 \"$2\""))
  #expect(script.range(of: "kill -0")!.lowerBound < script.range(of: "/usr/bin/open")!.lowerBound)
  #expect(script.contains("/usr/bin/open -a \"$1\""))
}

@Test @MainActor func helperReportedUnconfirmedRecoveryDisablesIdleEscapeOnRetry() async {
  let helper = FakeHelper()
  var restoring = FanControlStatus()
  restoring.phase = .restoring
  helper.unregisterError = UnconfirmedFanRestore(status: restoring)
  let fan = FanControlModel(helper: helper)
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(fan.status.phase == .restoring)
  helper.unregisterError = HelperConnectionError.incompatibleVersion
  fan.removeHelper()
  await eventually { !fan.isBusy }
  #expect(helper.removalPermissions == [true, false])
  #expect(fan.registrationStatus == .enabled)
}
