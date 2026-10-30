import SwiftUI

/// Both entry points observe the same authorization intent and helper-confirmed state.
struct FanControlView: View {
  let model: AppModel
  @State private var showsError = false

  private var control: FanControlModel { model.fanControl }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      if model.powerDetails.knownFanCount == 0 && !control.isOn {
        Text("此 Mac 无风扇")
          .font(.system(size: 11)).foregroundStyle(.secondary)
      } else if !control.hasCertificate && !control.isOn {
        HStack {
          Text("风扇控制").font(.system(size: 13))
          Spacer()
          Text("仅监控").font(.system(size: 11)).foregroundStyle(.secondary)
          Button("设置…") { model.onOpenFanSetup?() }.controlSize(.small)
        }
      } else {
        controlContent
      }
    }
  }

  private var controlContent: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text("最大风扇转速")
        Spacer()
        Toggle(
          "最大风扇转速",
          isOn: Binding(
            get: { control.isOn },
            set: { control.setEnabled($0, duration: model.preferences.fanDuration) })
        )
        .labelsHidden().toggleStyle(.switch).controlSize(.small)
        .disabled(
          control.isBusy
            || (!control.isOn && (!control.hasCertificate || model.powerDetails.knownFanCount == 0))
        )
        .help(control.registrationDescription)
      }.font(.system(size: 13))

      HStack {
        if control.isBusy { ProgressView().controlSize(.mini) }
        Text(statusText).lineLimit(1)
        if control.error != nil || control.status.phase == .failed {
          Button {
            showsError.toggle()
          } label: {
            Image(systemName: "info.circle")
          }
          .buttonStyle(.plain).help("查看详情").accessibilityLabel("风扇控制错误详情")
          .popover(isPresented: $showsError) {
            Text(control.error ?? control.message)
              .font(.system(size: 12)).textSelection(.enabled)
              .padding(14).frame(width: 280)
          }
        }
        Spacer(minLength: 4)
        if control.registrationStatus == .requiresApproval {
          Button("去授权", action: control.openSettings).controlSize(.mini)
        } else if let seconds = control.status.remainingSeconds {
          Text("\(max(1, (seconds + 59) / 60)) 分钟后恢复").fixedSize()
        }
      }.font(.system(size: 11)).foregroundStyle(.secondary).frame(height: 18)
        .help(control.error ?? control.message)
    }
  }

  private var statusText: String {
    if control.waitingForApproval { return "等待授权 · 批准后开启" }
    switch control.status.phase {
    case .restoring: return control.error == nil ? "正在恢复自动…" : "恢复自动未确认"
    case .enabling: return "正在开启…"
    case .maximum: return "全速运行"
    case .failed: return "已恢复自动"
    case .automatic:
      if control.error != nil { return "操作未完成 · 系统自动" }
      if control.registrationStatus == .requiresApproval { return "等待授权" }
      return control.registrationStatus == .enabled ? "系统自动" : "首次开启需授权"
    }
  }
}
