import AppKit

/// 通用：开机自启与两个菜单栏入口的互斥开关。
@MainActor
final class GeneralSettingsPage: SettingsPageController {
  private let loginSwitch = SettingsUI.switchControl("开机自启", target: nil, action: nil)
  private let networkSwitch = SettingsUI.switchControl("显示网速", target: nil, action: nil)
  private let powerSwitch = SettingsUI.switchControl("显示功率", target: nil, action: nil)
  private var approvalRow: NSView!
  private var approvalSeparator: NSView!
  private var isRefreshing = false

  override func loadView() {
    let scaffold = SettingsPageScaffold(title: "通用")
    let openSettings = SettingsUI.button(
      "打开系统设置…", target: self, action: #selector(openLoginSettings))
    approvalRow = SettingsUI.row("等待系统批准", control: openSettings)
    approvalSeparator = SettingsUI.separator()
    let startupRows: [NSView] = [
      SettingsUI.row("开机自启", control: loginSwitch),
      approvalSeparator,
      approvalRow,
    ]
    let menuRows: [NSView] = [
      SettingsUI.row("显示网速", control: networkSwitch, help: "至少保留一个菜单栏入口"),
      SettingsUI.separator(),
      SettingsUI.row(
        "显示功率", control: powerSwitch, help: "至少保留一个菜单栏入口；全速散热时保留功率入口"),
    ]
    scaffold.addGroup(
      SettingsUI.group(title: "启动", rows: startupRows))
    scaffold.addGroup(
      SettingsUI.group(title: "菜单栏", rows: menuRows))
    view = scaffold.view

    loginSwitch.target = self
    loginSwitch.action = #selector(loginToggled)
    networkSwitch.target = self
    networkSwitch.action = #selector(networkToggled)
    powerSwitch.target = self
    powerSwitch.action = #selector(powerToggled)
    refresh()
  }

  override func refresh() {
    guard isViewLoaded else { return }
    isRefreshing = true
    defer { isRefreshing = false }
    loginSwitch.state = model.loginItem.isRegistered ? .on : .off
    loginSwitch.isEnabled = !model.loginItem.isBusy
    loginSwitch.toolTip = model.loginItem.description
    loginSwitch.setAccessibilityHelp(model.loginItem.description)
    networkSwitch.state = model.preferences.showNetwork ? .on : .off
    networkSwitch.isEnabled = model.preferences.showPower
    powerSwitch.state = model.preferences.showPower ? .on : .off
    powerSwitch.isEnabled = model.preferences.showNetwork && !model.fanControl.status.isForced
    let waitingForApproval = model.loginItem.status == .requiresApproval
    approvalRow.isHidden = !waitingForApproval
    approvalSeparator.isHidden = !waitingForApproval
  }

  @objc private func loginToggled() {
    guard !isRefreshing else { return }
    let enabled = loginSwitch.state == .on
    Task { await model.loginItem.setEnabled(enabled) }
  }

  @objc private func networkToggled() {
    guard !isRefreshing else { return }
    model.preferences.showNetwork = networkSwitch.state == .on
    model.configurationChanged()
    refresh()
  }

  @objc private func powerToggled() {
    guard !isRefreshing else { return }
    model.preferences.showPower = powerSwitch.state == .on
    model.configurationChanged()
    refresh()
  }

  @objc private func openLoginSettings() { model.loginItem.openSettings() }
}
