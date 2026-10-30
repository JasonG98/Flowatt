import FlowattCore
import Foundation
import Observation
import ServiceManagement

/// MainActor owns UI intent and tasks; the helper remains the authority on hardware state.
@Observable final class FanControlModel {
  private(set) var status = FanControlStatus()
  private(set) var registrationStatus: SMAppService.Status
  private(set) var isBusy = false
  private(set) var waitingForApproval = false
  private(set) var error: String?
  let hasCertificate: Bool
  @ObservationIgnored var onChange: (() -> Void)?
  @ObservationIgnored private let helper: any FanHelperClient
  @ObservationIgnored private var operation: Task<Void, Never>?
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var pending: (duration: Double, deadline: Double)?

  init(helper: any FanHelperClient = HelperClient()) {
    self.helper = helper
    hasCertificate = helper.hasCertificate
    registrationStatus = helper.registrationStatus
  }

  var isOn: Bool { waitingForApproval || status.isForced }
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

  func refresh(now: Double = ProcessInfo.processInfo.systemUptime) {
    applyRegistrationStatus(helper.registrationStatus, now: now)
  }

  /// Applies a registration status read off the main thread. Only the `Int` raw value crosses
  /// the concurrency boundary; the enum is reconstructed on MainActor before pending logic.
  func applyRegistrationRawValue(
    _ rawValue: Int, now: Double = ProcessInfo.processInfo.systemUptime
  ) {
    guard let newStatus = SMAppService.Status(rawValue: rawValue) else { return }
    switch newStatus {
    case .notRegistered, .enabled, .requiresApproval, .notFound:
      applyRegistrationStatus(newStatus, now: now)
    default:
      return
    }
  }

  private func applyRegistrationStatus(_ newStatus: SMAppService.Status, now: Double) {
    registrationStatus = newStatus
    guard let pending else { return }
    if now >= pending.deadline {
      clearPending()
      error = "等待授权已超过 5 分钟，请重新开启风扇开关。"
    } else if registrationStatus == .enabled {
      clearPending()
      beginMaximum(duration: pending.duration)
    } else if registrationStatus != .requiresApproval {
      clearPending()
      error = "风扇授权未完成，请重新开启风扇开关。"
    }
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
        let initial = try await helper.requestMaximum(duration: duration)
        guard isCurrent(token) else { return }
        status = initial
        isBusy = false
        onChange?()
        while [.enabling, .maximum].contains(status.phase) {
          try await Task.sleep(for: .seconds(5))
          guard isCurrent(token) else { return }
          let current = try await helper.status()
          guard isCurrent(token) else { return }
          status = current
          onChange?()
          guard [.enabling, .maximum].contains(current.phase) else { break }
          let renewed = try await helper.renewMaximum(duration: duration)
          guard isCurrent(token) else { return }
          status = renewed
          onChange?()
        }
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
        status = restored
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
  func checkRecovery() async {
    guard status.phase == .restoring, !isBusy, registrationStatus == .enabled else { return }
    let token = generation
    do {
      let recovered = try await helper.status()
      guard isCurrent(token) else { return }
      status = recovered
      if !recovered.isForced { error = nil }
      onChange?()
    } catch {
      // Keep recovery unconfirmed; the helper watchdog owns retries.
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
        // HelperClient confirms automatic mode before unregistering the daemon.
        try await helper.unregister()
        guard isCurrent(token) else { return }
        status = FanControlStatus()
      } catch {
        guard isCurrent(token) else { return }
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
  private func markUnconfirmed(_ error: any Error) {
    self.error = error.localizedDescription
    status.phase = .restoring
    status.remainingSeconds = nil
    status.message = "连接或恢复未确认，等待助手恢复系统自动"
    helper.disconnect()
  }
}
