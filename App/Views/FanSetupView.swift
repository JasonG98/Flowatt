import AppKit
import SwiftUI

/// Presented by the settings window so closing a transient menu panel cannot dismiss setup.
struct FanSetupView: View {
  let control: FanControlModel
  @Environment(\.dismiss) private var dismiss
  @State private var copied = false
  @State private var actionError: String?
  private let buildCommand = "./script/build_and_run.sh --fan-control --build-only"

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      VStack(alignment: .leading, spacing: 7) {
        Text("设置风扇控制").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
        Text("风扇助手需要管理员权限。签名用于确认控制命令来自你的 Flowatt。")
          .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }.padding(24)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 22) {
          step(1, title: "准备签名版本", complete: control.hasCertificate) {
            if control.hasCertificate {
              Text("当前应用已有证书签名。")
            } else {
              Text(
                "打开 Xcode 的 Settings → Apple Accounts，登录账号。在 Manage Certificates 中点 ＋，创建 Apple Development 证书。"
              )
              Button("打开 Xcode", action: openXcode)
              Text("然后在 Flowatt 源码目录运行下方命令。只有一个合适的证书时会自动选择；多个证书时会提示你选择。")
              Text(buildCommand).font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
              Button(copied ? "已复制构建命令" : "复制构建命令") {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(buildCommand, forType: .string)
              }
              Text("构建后打开 dist/Flowatt.app，并将它保留在固定位置。")
            }
          }
          step(2, title: "允许后台助手", complete: control.registrationStatus == .enabled) {
            Text("在签名版本中开启“最大风扇转速”，按提示前往系统设置 → 通用 → 登录项与扩展，允许 Flowatt 后台助手。")
            if control.hasCertificate && control.registrationStatus == .requiresApproval {
              Button("打开系统设置…", action: control.openSettings)
            }
          }
          step(3, title: "确认风扇响应", complete: false) {
            Text("批准后返回 Flowatt，观察实际转速。默认全速运行 15 分钟后恢复自动，也可随时关闭开关。")
            Text("签名和授权完成后，是否支持控制仍以这台 Mac 的实际响应为准。")
          }
          if let actionError {
            Text(actionError).foregroundStyle(.secondary).textSelection(.enabled)
          }
        }
        .font(.system(size: 12))
        .controlSize(.small)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      Divider()
      HStack {
        Text("准备期间，网速与功率监控可照常使用。")
          .font(.system(size: 11)).foregroundStyle(.secondary)
        Spacer()
        Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
      }.padding(20)
    }
    .frame(width: 540, height: 570)
    .onExitCommand { dismiss() }
  }

  private func step<Content: View>(
    _ number: Int, title: String, complete: Bool, @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(alignment: .top, spacing: 12) {
      Group {
        if complete {
          Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        } else {
          Text("\(number)").foregroundStyle(.secondary)
        }
      }.font(.system(size: 15, weight: .medium)).frame(width: 22)
        .accessibilityLabel(complete ? "已完成" : "步骤 \(number)")
      VStack(alignment: .leading, spacing: 9) {
        Text(title).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
        content().foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }.frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func openXcode() {
    actionError = nil
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.dt.Xcode")
    else {
      actionError = "未找到 Xcode，请安装后按上方步骤准备证书。"
      return
    }
    Task {
      do {
        _ = try await NSWorkspace.shared.openApplication(
          at: url, configuration: NSWorkspace.OpenConfiguration())
      } catch { actionError = "无法打开 Xcode：\(error.localizedDescription)" }
    }
  }
}
