import AppKit

/// 通用：开机自启与单菜单栏项的显示内容。
@MainActor
final class GeneralSettingsPage: SettingsPageController {
  private let loginSwitch = SettingsUI.switchControl("开机自启", target: nil, action: nil)
  private let loginErrorLabel = SettingsUI.note("")
  private let menuBarControl = NSSegmentedControl(
    labels: MenuBarContent.allCases.map(\.title), trackingMode: .selectOne, target: nil,
    action: nil)
  private var approvalRow: NSView!
  private var approvalSeparator: NSView!
  private var isRefreshing = false

  override func loadView() {
    let scaffold = SettingsPageScaffold(title: "通用")
    let openSettings = SettingsUI.button(
      "打开系统设置…", target: self, action: #selector(openLoginSettings))
    approvalRow = SettingsUI.row("等待系统批准", control: openSettings)
    approvalSeparator = SettingsUI.separator()
    loginErrorLabel.textColor = .systemRed
    let startupRows: [NSView] = [
      SettingsUI.row("开机自启", control: loginSwitch),
      approvalSeparator,
      approvalRow,
      loginErrorLabel,
    ]
    let menuRows: [NSView] = [
      SettingsUI.row(
        "菜单栏显示", control: menuBarControl,
        help: "Flowatt 只保留一个菜单栏项；全速散热时自动显示网速与功率")
    ]
    scaffold.addGroup(
      SettingsUI.group(title: "启动", rows: startupRows))
    scaffold.addGroup(
      SettingsUI.group(title: "菜单栏", rows: menuRows))
    view = scaffold.view

    loginSwitch.target = self
    loginSwitch.action = #selector(loginToggled)
    menuBarControl.target = self
    menuBarControl.action = #selector(menuBarContentChanged)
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
    menuBarControl.selectedSegment =
      MenuBarContent.allCases.firstIndex(of: model.preferences.menuBarContent) ?? 0
    let waitingForApproval = model.loginItem.status == .requiresApproval
    approvalRow.isHidden = !waitingForApproval
    approvalSeparator.isHidden = !waitingForApproval
    loginErrorLabel.stringValue = model.loginItem.error ?? ""
    loginErrorLabel.isHidden = model.loginItem.error == nil
  }

  @objc private func loginToggled() {
    guard !isRefreshing else { return }
    let enabled = loginSwitch.state == .on
    Task { await model.loginItem.setEnabled(enabled) }
  }

  @objc private func menuBarContentChanged() {
    guard !isRefreshing else { return }
    let index = menuBarControl.selectedSegment
    guard MenuBarContent.allCases.indices.contains(index) else { return }
    model.preferences.menuBarContent = MenuBarContent.allCases[index]
    model.configurationChanged()
    refresh()
  }

  @objc private func openLoginSettings() { model.loginItem.openSettings() }
}
