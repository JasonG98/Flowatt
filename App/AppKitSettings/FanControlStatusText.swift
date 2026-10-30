import FlowattCore
import ServiceManagement

/// Pure fan status text, independent of AppKit and of the model's mutable state.
/// Shared by the settings window now and by the AppKit panels in Phase B2.
enum FanControlStatusText {
  static func text(
    waitingForApproval: Bool, phase: FanPhase, hasError: Bool,
    registrationStatus: SMAppService.Status
  ) -> String {
    if waitingForApproval { return "等待授权 · 批准后开启" }
    switch phase {
    case .restoring: return hasError ? "恢复自动未确认" : "正在恢复自动…"
    case .enabling: return "正在开启…"
    case .maximum: return "全速运行"
    case .failed: return "已恢复自动"
    case .automatic:
      if hasError { return "操作未完成 · 系统自动" }
      if registrationStatus == .requiresApproval { return "等待授权" }
      return registrationStatus == .enabled ? "系统自动" : "首次开启需授权"
    }
  }

  @MainActor
  static func text(for control: FanControlModel) -> String {
    text(
      waitingForApproval: control.waitingForApproval, phase: control.status.phase,
      hasError: control.error != nil, registrationStatus: control.registrationStatus)
  }
}
