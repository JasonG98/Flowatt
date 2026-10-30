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
  var maximumReply: CheckedContinuation<FanControlStatus, any Error>?
  var restoreReply: CheckedContinuation<FanControlStatus, any Error>?
  func register() throws {
    registrations += 1
    registrationStatus = registrationResult
  }
  func unregister() async throws {
    _ = try await restore()
    registrationStatus = .notRegistered
  }
  func openSettings() { settingsOpened += 1 }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    maximumRequests.append(duration)
    if holdMaximum { return try await withCheckedThrowingContinuation { maximumReply = $0 } }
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
  func status() async throws -> FanControlStatus { state }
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
