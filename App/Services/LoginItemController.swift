import Foundation
import Observation
import ServiceManagement

protocol LoginItemService: AnyObject {
  var status: SMAppService.Status { get }
  func readRawStatus() async -> Int
  func register() throws
  func unregister() async throws
  func openSettings()
}

extension LoginItemService {
  func readRawStatus() async -> Int { status.rawValue }
}

final class SystemLoginItemService: LoginItemService {
  var status: SMAppService.Status { SMAppService.mainApp.status }
  func readRawStatus() async -> Int { await ServiceStatusProbe.loginItemRawStatus() }
  func register() throws { try SMAppService.mainApp.register() }
  func unregister() async throws { try await SMAppService.mainApp.unregister() }
  func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}

@Observable final class LoginItemController {
  private(set) var status: SMAppService.Status
  private(set) var isBusy = false
  var error: String?
  @ObservationIgnored private let service: any LoginItemService

  init(service: any LoginItemService = SystemLoginItemService()) {
    self.service = service
    status = service.status
  }

  // Pending approval is still registered, so the user can turn it off to cancel.
  var isRegistered: Bool { status == .enabled || status == .requiresApproval }
  var description: String {
    switch status {
    case .enabled: "已开启：登录 Mac 后在菜单栏运行。"
    case .requiresApproval: "等待批准：请在系统设置的“登录项与扩展”中允许 Flowatt。"
    case .notRegistered: "未开启：登录 Mac 后不会自动启动。"
    case .notFound: "系统尚未找到此登录项，请将 Flowatt 保留在固定位置后开启。"
    @unknown default: "无法确定登录项状态，请在系统设置中检查。"
    }
  }

  func refresh() { apply(service.status.rawValue) }

  /// Applies a status read off the main thread. Only the `Int` raw value crosses threads and
  /// unknown values leave the current state untouched.
  func apply(_ rawValue: Int) {
    guard let newStatus = SMAppService.Status(knownRawValue: rawValue) else { return }
    status = newStatus
  }

  func openSettings() { service.openSettings() }

  func setEnabled(_ enabled: Bool) async {
    guard !isBusy else { return }
    isBusy = true
    defer { isBusy = false }
    error = nil
    apply(await service.readRawStatus())
    let needsChange = enabled ? !isRegistered : status != .notRegistered
    var failure: (any Error)?
    if needsChange {
      do {
        if enabled {
          try service.register()
        } else {
          try await service.unregister()
        }
      } catch {
        failure = error
      }
      apply(await service.readRawStatus())
    }
    if enabled && status == .requiresApproval {
      service.openSettings()
    } else if let failure {
      error = "开机自启设置未完成：\(failure.localizedDescription)"
    }
  }
}
