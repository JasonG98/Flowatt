import FlowattCore
import ServiceManagement
import Testing

@testable import Flowatt

@Test @MainActor func fanControlStatusTextBranches() {
  let cases: [(Bool, FanPhase, Bool, SMAppService.Status, String)] = [
    (true, .automatic, false, .enabled, "等待授权 · 批准后开启"),
    (false, .restoring, false, .enabled, "正在恢复自动…"),
    (false, .restoring, true, .enabled, "恢复自动未确认"),
    (false, .enabling, false, .enabled, "正在开启…"),
    (false, .maximum, false, .enabled, "全速运行"),
    (false, .failed, false, .enabled, "已恢复自动"),
    (false, .automatic, true, .enabled, "操作未完成 · 系统自动"),
    (false, .automatic, false, .requiresApproval, "等待授权"),
    (false, .automatic, false, .enabled, "系统自动"),
    (false, .automatic, false, .notRegistered, "首次开启需授权"),
    (false, .automatic, false, .notFound, "首次开启需授权"),
  ]
  for item in cases {
    let text = FanControlStatusText.text(
      waitingForApproval: item.0, phase: item.1, hasError: item.2,
      registrationStatus: item.3)
    #expect(text == item.4)
  }
}
