import FlowattCore
import Foundation
import ServiceManagement
import Testing

@testable import Flowatt

// MARK: - A2: registration refresh cadence and off-main status application

@Test @MainActor func cadenceIsIdleUnlessAuthorizationOrForcedStateNeedsAttention() {
  #expect(
    ServiceRefreshCadence.interval(
      waitingForApproval: false, requiresApproval: false, restoring: false, fanForced: false) == 60)
  #expect(
    ServiceRefreshCadence.interval(
      waitingForApproval: true, requiresApproval: false, restoring: false, fanForced: false) == 5)
  #expect(
    ServiceRefreshCadence.interval(
      waitingForApproval: false, requiresApproval: true, restoring: false, fanForced: false) == 5)
  #expect(
    ServiceRefreshCadence.interval(
      waitingForApproval: false, requiresApproval: false, restoring: true, fanForced: false) == 5)
  #expect(
    ServiceRefreshCadence.interval(
      waitingForApproval: false, requiresApproval: false, restoring: false, fanForced: true) == 5)
  #expect(
    ServiceRefreshCadence.interval(
      waitingForApproval: true, requiresApproval: true, restoring: true, fanForced: true) == 5)
}

@MainActor private final class CadenceLoginService: LoginItemService {
  var status: SMAppService.Status = .notRegistered
  func register() throws {}
  func unregister() async throws {}
  func openSettings() {}
}

@Test @MainActor func loginItemAppliesRawStatusFromBackgroundReads() {
  let service = CadenceLoginService()
  let controller = LoginItemController(service: service)
  #expect(controller.status == .notRegistered)

  controller.apply(SMAppService.Status.enabled.rawValue)
  #expect(controller.status == .enabled)
  controller.apply(SMAppService.Status.requiresApproval.rawValue)
  #expect(controller.status == .requiresApproval)
  controller.apply(SMAppService.Status.notFound.rawValue)
  #expect(controller.status == .notFound)

  // Unknown raw values must not corrupt the last known state.
  controller.apply(99)
  #expect(controller.status == .notFound)
}

@MainActor private final class CadenceHelper: FanHelperClient {
  var registrationStatus: SMAppService.Status = .notRegistered
  var registrationResult: SMAppService.Status = .requiresApproval
  var hasCertificate = true
  var maximumRequests: [Double] = []
  var state = FanControlStatus()
  var settingsOpened = 0
  func register() throws { registrationStatus = registrationResult }
  func unregister(allowUnreachable: Bool) async throws -> HelperRemoval {
    registrationStatus = .notRegistered
    return .notEnabled
  }
  func openSettings() { settingsOpened += 1 }
  func requestMaximum(duration: Double) async throws -> FanControlStatus {
    maximumRequests.append(duration)
    state.phase = .enabling
    return state
  }
  func renewMaximum(duration: Double) async throws -> FanControlStatus { state }
  func restore() async throws -> FanControlStatus {
    state = FanControlStatus()
    return state
  }
  func status() async throws -> FanControlStatus { state }
  func disconnect() {}
}

@MainActor private func waitUntil(
  _ condition: @MainActor () -> Bool, nanoseconds: UInt64 = 2_000_000_000
) async {
  let deadline = ContinuousClock.now + .nanoseconds(Int(nanoseconds))
  while !condition() && ContinuousClock.now < deadline {
    try? await Task.sleep(for: .milliseconds(1))
  }
  #expect(condition())
}

@Test @MainActor func pendingApprovalContinuesThroughBackgroundStatusApply() async {
  let helper = CadenceHelper()
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 1800)
  #expect(fan.waitingForApproval)
  #expect(helper.maximumRequests.isEmpty)

  // Simulates the background probe reporting the approved daemon status.
  fan.applyRegistrationRawValue(SMAppService.Status.enabled.rawValue)
  await waitUntil { !helper.maximumRequests.isEmpty }
  #expect(helper.maximumRequests == [1800])
  #expect(!fan.waitingForApproval)
  await fan.terminate()
}

@Test @MainActor func backgroundStatusApplyKeepsPendingUntilStillPending() async {
  let helper = CadenceHelper()
  let fan = FanControlModel(helper: helper)
  fan.setEnabled(true, duration: 900)
  #expect(fan.waitingForApproval)

  fan.applyRegistrationRawValue(SMAppService.Status.requiresApproval.rawValue)
  #expect(fan.waitingForApproval)
  #expect(helper.maximumRequests.isEmpty)

  // An unknown raw value must leave both the visible status and the pending intent untouched.
  fan.applyRegistrationRawValue(99)
  #expect(fan.waitingForApproval)
  #expect(helper.maximumRequests.isEmpty)

  // Cancelling the approval removes the intent, so a later approval must not start fans.
  fan.stop()
  fan.applyRegistrationRawValue(SMAppService.Status.enabled.rawValue)
  #expect(helper.maximumRequests.isEmpty)
  #expect(!fan.isOn)
}
