import Foundation
import Observation
import ServiceManagement

/// Reads login-item status off the main thread. Only the Sendable raw value crosses back
/// to MainActor; the enum is reconstructed there.
enum LoginItemStatusProbe {
  @concurrent nonisolated static func readRawStatus() async -> Int {
    SMAppService.mainApp.status.rawValue
  }
}

protocol LoginItemService: AnyObject {
  var status: SMAppService.Status { get }
  func register() throws
  func unregister() async throws
  func openSettings()
}

final class SystemLoginItemService: LoginItemService {
  var status: SMAppService.Status { SMAppService.mainApp.status }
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
    guard let newStatus = SMAppService.Status(rawValue: rawValue) else { return }
    switch newStatus {
    case .notRegistered, .enabled, .requiresApproval, .notFound:
      status = newStatus
    default:
      return
    }
  }

  func openSettings() { service.openSettings() }

  func setEnabled(_ enabled: Bool) async {
    guard !isBusy else { return }
    isBusy = true
    error = nil
    defer {
      refresh()
      isBusy = false
    }
    refresh()
    do {
      if enabled {
        if status != .enabled && status != .requiresApproval { try service.register() }
      } else if status != .notRegistered {
        try await service.unregister()
      }
      refresh()
      if enabled && status == .requiresApproval { service.openSettings() }
    } catch {
      refresh()
      if enabled && status == .requiresApproval {
        service.openSettings()
      } else {
        self.error = "开机自启设置未完成：\(error.localizedDescription)"
      }
    }
  }
}
