import ServiceManagement
import SwiftUI

struct SettingsView: View {
  @Bindable var model: AppModel
  let section: SettingsSection

  var body: some View {
    @Bindable var preferences = model.preferences
    SettingsPage(title: section.title) {
      VStack(alignment: .leading, spacing: 20) {
        switch section {
        case .settings:
          settingsGroup("启动") {
            settingRow("开机自启") {
              Toggle(
                "开机自启",
                isOn: Binding(
                  get: { model.loginItem.isRegistered },
                  set: { enabled in Task { await model.loginItem.setEnabled(enabled) } })
              ).disabled(model.loginItem.isBusy).help(model.loginItem.description)
            }
            if model.loginItem.status == .requiresApproval {
              Divider()
              settingRow("等待系统批准") {
                Button("打开系统设置…", action: model.loginItem.openSettings)
              }
            }
          }
          settingsGroup("菜单栏") {
            settingRow("显示网速") {
              Toggle("显示网速", isOn: $preferences.showNetwork).disabled(!preferences.showPower)
                .help("至少保留一个菜单栏入口")
            }
            Divider()
            settingRow("显示功率") {
              Toggle("显示功率", isOn: $preferences.showPower).disabled(
                !preferences.showNetwork || model.fanControl.status.isForced
              )
              .help("至少保留一个菜单栏入口；全速散热时保留功率入口")
            }
          }
        case .network:
          settingsGroup("采样与显示") {
            settingRow("刷新间隔") {
              Picker("网速刷新间隔", selection: $preferences.networkInterval) {
                ForEach([1.0, 2, 5], id: \.self) { Text("\(Int($0)) 秒").tag($0) }
              }.neutralPicker(width: 90)
            }
            Divider()
            settingRow("网速单位") {
              Picker("网速单位", selection: $preferences.bits) {
                Text("字节 / 秒").tag(false)
                Text("比特 / 秒").tag(true)
              }.neutralPicker(width: 120)
            }
            Divider()
            settingRow("统计的网卡") {
              Picker("统计的网卡", selection: $preferences.interface) {
                Text("自动 · 所有物理接口").tag("")
                ForEach(model.interfaceNames.keys.sorted(), id: \.self) { name in
                  Text("\(model.interfaceNames[name] ?? name) · \(name)").tag(name)
                }
                if !preferences.interface.isEmpty
                  && model.interfaceNames[preferences.interface] == nil
                {
                  Text("\(preferences.interface) · 未连接").tag(preferences.interface)
                }
              }.neutralPicker(width: 210)
                .help("自动汇总所有已连接的物理网络接口")
            }
          }
        case .power:
          settingsGroup("功率") {
            settingRow("刷新间隔") {
              Picker("功率刷新间隔", selection: $preferences.powerInterval) {
                ForEach([1.0, 2, 5, 10], id: \.self) { Text("\(Int($0)) 秒").tag($0) }
              }.neutralPicker(width: 90)
            }
          }
          settingsGroup("风扇") {
            FanControlView(model: model).padding(.vertical, 12)
            Divider()
            settingRow("全速后恢复自动") {
              Picker("全速后恢复自动", selection: $preferences.fanDuration) {
                Text("15 分钟").tag(900.0)
                Text("30 分钟").tag(1800.0)
                Text("60 分钟").tag(3600.0)
                Text("不限").tag(0.0)
              }.neutralPicker(width: 120)
                .help("用于下一次全速运行")
            }
          }
          if model.fanControl.canRemoveHelper {
            Button("移除风扇控制助手", action: model.fanControl.removeHelper)
              .disabled(model.fanControl.isBusy)
          }
        case .about:
          EmptyView()
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .toggleStyle(.switch).controlSize(.small)
    .onChange(of: preferences.showNetwork) { model.configurationChanged() }
    .onChange(of: preferences.showPower) { model.configurationChanged() }
    .onChange(of: preferences.bits) { model.configurationChanged() }
    .onChange(of: preferences.networkInterval) { model.configurationChanged() }
    .onChange(of: preferences.powerInterval) { model.configurationChanged() }
    .onChange(of: preferences.interface) { model.interfaceChanged() }
    .onAppear {
      model.refreshServices()
      model.refreshInterfaces()
    }
    .alert(
      "设置未完成",
      isPresented: Binding(
        get: { model.loginItem.error != nil }, set: { if !$0 { model.loginItem.error = nil } })
    ) {
      Button("好") { model.loginItem.error = nil }
    } message: {
      Text(model.loginItem.error ?? "")
    }
  }

  private func settingRow<Content: View>(
    _ title: String, @ViewBuilder content: () -> Content
  ) -> some View {
    HStack(spacing: 16) {
      Text(title)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      content().labelsHidden()
    }.font(.system(size: 13)).frame(minHeight: 24).padding(.vertical, 11)
  }

  private func settingsGroup<Content: View>(
    _ title: String, @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        .padding(.horizontal, 3).accessibilityAddTraits(.isHeader)
      VStack(spacing: 0, content: content)
        .padding(.horizontal, 14).padding(.vertical, 2)
        .modifier(SettingsCardSurface())
    }
  }
}

extension View {
  fileprivate func neutralPicker(width: CGFloat) -> some View {
    pickerStyle(.menu).tint(.primary).controlSize(.regular).frame(width: width)
  }
}

private struct SettingsCardSurface: ViewModifier {
  @Environment(\.colorScheme) private var colorScheme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
    content
      .background(
        shape.fill(
          colorScheme == .dark
            ? Color.white.opacity(0.055) : Color.black.opacity(0.035))
      )
      .overlay(shape.strokeBorder(.separator, lineWidth: 1).allowsHitTesting(false))
  }
}
