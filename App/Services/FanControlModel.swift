import AppKit
import FlowattCore
import FlowattShared
import Foundation
import Observation
import ServiceManagement
import os

private let fanLogger = Logger(subsystem: FlowattIdentity.app, category: "fan-control")

/// MainActor owns UI intent and tasks; the helper remains the authority on hardware state.
@Observable final class FanControlModel {
  private(set) var status = FanControlStatus() {
    didSet {
      if oldValue.phase != status.phase {
        fanLogger.info("Fan phase changed to \(self.status.phase.rawValue, privacy: .public)")
      }
    }
  }
  private(set) var registrationStatus: SMAppService.Status
  private(set) var isBusy = false
  private(set) var waitingForApproval = false
  private(set) var error: String?
  var hasCertificate: Bool { helper.hasCertificate }
  private var isSigning = false
  @ObservationIgnored var onChange: (() -> Void)?
  @ObservationIgnored private let helper: any FanHelperClient
  @ObservationIgnored private let waitForRenewal: @Sendable () async throws -> Void
  // A launch-time restore probe alone is not evidence that this session forced the fans.
  @ObservationIgnored private var requiresConfirmedRestore = false
  @ObservationIgnored private var operation: Task<Void, Never>?
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var pending: (duration: Double, deadline: Double)?

  private static let rejectedRequestMessage = "风扇控制请求未被接受，请稍后重试。"
  private static let helperUnavailableMessage =
    "无法确认系统自动模式：风扇助手已不可用。请重新开启风扇开关以重新授权。"

  init(
    helper: any FanHelperClient = HelperClient(),
    waitForRenewal: @escaping @Sendable () async throws -> Void = {
      try await Task.sleep(for: .seconds(5))
    }
  ) {
    self.helper = helper
    self.waitForRenewal = waitForRenewal
    registrationStatus = helper.registrationStatus
  }

  /// True while the user's fan intent is active. An unconfirmed restore whose helper
  /// registration was revoked falls back to the "not authorized" state, so the switch can
  /// re-register instead of staying locked on forever (review P2-4).
  var isOn: Bool { waitingForApproval || (status.isForced && registrationStatus == .enabled) }
  var canRemoveHelper: Bool {
    registrationStatus == .enabled || registrationStatus == .requiresApproval
  }
  var registrationDescription: String {
    if !hasCertificate { return "当前版本可查看转速。完成一次签名设置后，即可申请风扇控制权限。" }
    switch registrationStatus {
    case .enabled: return "风扇控制已授权。退出、睡眠或连接中断时恢复系统自动。"
    case .requiresApproval: return "请在系统设置的“登录项与扩展”中允许 Flowatt 后台助手。"
    case .notRegistered, .notFound:
      return "首次开启将尝试安装风扇控制助手，并请求系统批准。"
    @unknown default: return "无法确定风扇助手状态，请检查系统设置。"
    }
  }
  var message: String {
    waitingForApproval ? "等待系统批准，批准后开启全速；关闭开关可取消。" : status.message
  }

  func openSettings() { helper.openSettings() }

  /// Re-signs the installed bundle with a local self-signed identity, then relaunches so the
  /// running process reports the new certificate. The helper can only register after this.
  func signLocallyAndRelaunch() async {
    guard !isSigning else { return }
    isSigning = true
    error = nil
    onChange?()
    do {
      // Signing blocks on openssl and codesign; keep the main thread free so the sheet repaints.
      try await Task.detached { try LocalAppSigner.signInstalledApp() }.value
      try relaunch()
    } catch {
      isSigning = false
      self.error = error.localizedDescription
      onChange?()
    }
  }

  /// Signing rewrites the running binary, so the process must restart to load the new code.
  /// `LSMultipleInstancesProhibited` forbids a second instance while this one lives, and a
  /// new instance started before this one exits fails the helper's dynamic signature check
  /// (disk no longer matches the old process). A detached shell waits for this PID to
  /// disappear, then opens the freshly signed bundle.
  private func relaunch() throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = [
      "-c", Self.relaunchScript, "flowatt-relaunch",
      Bundle.main.bundleURL.path, String(ProcessInfo.processInfo.processIdentifier),
    ]
    try process.run()
    NSApp.terminate(nil)
  }

  /// Runs after this process exits: waits for PID `$2` to disappear, then opens bundle `$1`.
  /// Arguments arrive via `$1`/`$2` so a path with spaces or quotes cannot alter the script.
  nonisolated static let relaunchScript = """
    while kill -0 "$2" 2>/dev/null; do sleep 0.2; done
    sleep 0.5
    /usr/bin/open -a "$1"
    """

  func refresh(now: Double = ProcessInfo.processInfo.systemUptime) {
    applyRegistrationStatus(helper.registrationStatus, now: now)
  }

  /// Applies a registration status read off the main thread. Only the `Int` raw value crosses
  /// the concurrency boundary; the enum is reconstructed on MainActor before pending logic.
  func applyRegistrationRawValue(
    _ rawValue: Int, now: Double = ProcessInfo.processInfo.systemUptime
  ) {
    guard let newStatus = SMAppService.Status(knownRawValue: rawValue) else { return }
    applyRegistrationStatus(newStatus, now: now)
  }

  private func applyRegistrationStatus(_ newStatus: SMAppService.Status, now: Double) {
    registrationStatus = newStatus
    if let pending {
      if now >= pending.deadline {
        clearPending()
        error = "等待授权已超过 5 分钟，请重新开启风扇开关。"
      } else if newStatus == .enabled {
        clearPending()
        beginMaximum(duration: pending.duration)
      } else if newStatus != .requiresApproval {
        clearPending()
        error = "风扇授权未完成，请重新开启风扇开关。"
      }
      return
    }
    guard newStatus != .enabled, status.isForced, status.phase != .restoring else { return }
    // The helper was unregistered while fans may still be forced. It is gone, so automatic
    // mode can no longer be confirmed here: keep the unconfirmed phase, surface a clear
    // error, and let the switch re-register instead of spinning forever (review P2-4).
    generation += 1
    operation?.cancel()
    operation = nil
    isBusy = false
    status.phase = .restoring
    status.remainingSeconds = nil
    status.message = "等待助手确认系统自动模式"
    error = Self.helperUnavailableMessage
    helper.disconnect()
    onChange?()
  }

  func setEnabled(_ enabled: Bool, duration: Double) {
    if !enabled {
      stop()
      return
    }
    guard !isBusy, !isOn else { return }
    error = nil
    guard hasCertificate else {
      error = registrationDescription
      return
    }
    guard [0.0, 900, 1800, 3600].contains(duration) else {
      error = "请选择有效的全速时长。"
      return
    }
    registrationStatus = helper.registrationStatus
    if registrationStatus != .enabled {
      do { try helper.register() } catch {
        registrationStatus = helper.registrationStatus
        // Registration can report launch denied while correctly entering approval state.
        guard registrationStatus == .requiresApproval else {
          self.error = "风扇授权未完成：\(error.localizedDescription)"
          return
        }
      }
      registrationStatus = helper.registrationStatus
      if registrationStatus == .requiresApproval {
        pending = (duration, ProcessInfo.processInfo.systemUptime + 300)
        waitingForApproval = true
        helper.openSettings()
        return
      }
      guard registrationStatus == .enabled else {
        error = registrationDescription
        return
      }
    }
    beginMaximum(duration: duration)
  }

  private func beginMaximum(duration: Double) {
    guard !isBusy else { return }
    generation += 1
    let token = generation
    operation?.cancel()
    isBusy = true
    error = nil
    operation = Task { [weak self] in
      guard let self, isCurrent(token) else { return }
      do {
        try await runMaximum(token: token, duration: duration)
      } catch is CancellationError {
        // stop(), removal, or termination owns restoration after cancellation.
      } catch {
        guard isCurrent(token) else { return }
        markUnconfirmed(error)
      }
      if isCurrent(token) {
        isBusy = false
        operation = nil
        onChange?()
      }
    }
  }

  /// Requests maximum, then renews the lease every 5 s while the helper keeps it applied.
  private func runMaximum(token: Int, duration: Double) async throws {
    let previousRisk = requiresConfirmedRestore
    requiresConfirmedRestore = true
    let initial: FanControlStatus
    do { initial = try await helper.requestMaximum(duration: duration) } catch let error
      as MaximumRequestNotSent
    {
      if isCurrent(token) { requiresConfirmedRestore = previousRisk }
      throw error
    }
    guard isCurrent(token) else { return }
    accept(initial)
    isBusy = false
    onChange?()
    guard [.enabling, .maximum].contains(initial.phase) else {
      // The helper reports rejections as its current status plus a message, never a throw.
      error =
        initial.message == FanControlStatus().message
        ? Self.rejectedRequestMessage : initial.message
      return
    }
    while [.enabling, .maximum].contains(status.phase) {
      try await waitForRenewal()
      guard isCurrent(token) else { return }
      let renewed = try await helper.renewMaximum(duration: duration)
      guard isCurrent(token) else { return }
      accept(renewed)
      onChange?()
    }
  }

  /// Also used on launch and wake; enabling stays unavailable until restore replies.
  func stop() {
    clearPending()
    generation += 1
    let token = generation
    operation?.cancel()
    operation = nil
    helper.disconnect()
    registrationStatus = helper.registrationStatus
    isBusy = false
    error = nil
    guard registrationStatus == .enabled else {
      if status.isForced {
        status.phase = .restoring
        status.message = "等待助手确认系统自动模式"
        error = Self.helperUnavailableMessage
      }
      onChange?()
      return
    }
    isBusy = true
    status.phase = .restoring
    status.message = "正在恢复系统自动…"
    onChange?()
    operation = Task { [weak self] in
      guard let self, isCurrent(token) else { return }
      do {
        let restored = try await helper.restore()
        guard isCurrent(token) else { return }
        accept(restored)
      } catch {
        guard isCurrent(token) else { return }
        markUnconfirmed(error)
      }
      isBusy = false
      operation = nil
      onChange?()
    }
  }

  /// Runs on the existing sampling loop, including while the preferences window is open.
  /// Confirmation no longer requires an enabled registration: a re-registered helper may
  /// already be reachable while the app still shows the unconfirmed restore state.
  func checkRecovery() async {
    guard status.phase == .restoring, !isBusy, !waitingForApproval else { return }
    guard registrationStatus == .enabled || requiresConfirmedRestore else { return }
    let token = generation
    do {
      let recovered = try await helper.status()
      guard isCurrent(token) else { return }
      accept(recovered)
      if !recovered.isForced { error = nil }
      onChange?()
    } catch {
      guard isCurrent(token) else { return }
      // Never report automatic mode on a failed confirmation; the helper watchdog keeps
      // retrying and the error is surfaced once per unconfirmed episode.
      guard self.error == nil else { return }
      self.error =
        registrationStatus == .enabled
        ? "暂时无法确认系统自动模式，助手仍在尝试恢复。" : Self.helperUnavailableMessage
    }
  }

  func removeHelper() {
    guard !isBusy else { return }
    clearPending()
    generation += 1
    let token = generation
    operation?.cancel()
    helper.disconnect()
    isBusy = true
    error = nil
    operation = Task { [weak self] in
      guard let self, isCurrent(token) else { return }
      do {
        let result = try await helper.unregister(allowUnreachable: !requiresConfirmedRestore)
        guard isCurrent(token) else { return }
        switch result {
        case .restored(let restored): accept(restored)
        case .notEnabled: break
        case .unreachable:
          status.phase = .restoring
          status.remainingSeconds = nil
          status.message = "助手已移除，系统自动模式未经确认。"
          error = status.message
        }
      } catch {
        guard isCurrent(token) else { return }
        if let unconfirmed = error as? UnconfirmedFanRestore {
          requiresConfirmedRestore = true
          status = unconfirmed.status
        }
        markUnconfirmed(error)
      }
      registrationStatus = helper.registrationStatus
      isBusy = false
      operation = nil
      onChange?()
    }
  }

  func terminate() async {
    clearPending()
    generation += 1
    operation?.cancel()
    operation = nil
    helper.disconnect()
    if helper.registrationStatus == .enabled { _ = try? await helper.restore() }
    helper.disconnect()
  }

  private func clearPending() {
    pending = nil
    waitingForApproval = false
  }
  private func isCurrent(_ token: Int) -> Bool { token == generation && !Task.isCancelled }
  private func accept(_ state: FanControlStatus) {
    status = state
    requiresConfirmedRestore = state.isForced
  }
  private func markUnconfirmed(_ error: any Error) {
    fanLogger.error("Fan operation failed: \(error.localizedDescription, privacy: .private)")
    self.error = error.localizedDescription
    // Only a possibly-forced fan state warrants the unconfirmed restore UI; a failed request
    // or a failed removal of an idle helper must not claim fans may still be spinning.
    helper.disconnect()
    guard status.isForced || requiresConfirmedRestore else { return }
    status.phase = .restoring
    status.remainingSeconds = nil
    status.message = "连接或恢复未确认，等待助手恢复系统自动"
  }
}
