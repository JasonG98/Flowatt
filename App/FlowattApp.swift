import AppKit
import os

@main struct FlowattApp {
  static func main() {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
  }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
  private let model = AppModel()
  private var status: StatusItemController?
  private var settingsWindowController: AppKitSettingsWindowController?
  private let logger = Logger(subsystem: "io.flowatt.app", category: "lifecycle")
  func applicationDidFinishLaunching(_ notification: Notification) {
    installMainMenu()
    let status = StatusItemController(model: model)
    status.openSettings = { [weak self] in self?.showSettings() }
    status.openAbout = { [weak self] in self?.showAbout() }
    self.status = status
    model.onOpenFanSetup = { [weak self] in
      guard let self else { return }
      showPreferences(section: .power)
      settingsWindowController?.presentFanSetupSheet()
    }
    model.onStatusChange = { [weak status] in status?.update() }
    status.update()
    model.start()
    let notifications = NSWorkspace.shared.notificationCenter
    notifications.addObserver(
      self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
    notifications.addObserver(
      self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    notifications.addObserver(
      self, selector: #selector(screenChanged), name: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(screenChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    logger.info("Flowatt menu bar ready")
    if CommandLine.arguments.contains("--settings") { showSettings() }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    showSettings()
    return false
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    status?.closePanel()
    Task {
      await model.terminate()
      sender.reply(toApplicationShouldTerminate: true)
    }
    return .terminateLater
  }
  func applicationDidBecomeActive(_ notification: Notification) { model.refreshServices() }
  func applicationDidResignActive(_ notification: Notification) { status?.closePanel() }
  private func showSettings() {
    showPreferences(section: .settings)
  }
  private func showAbout() {
    showPreferences(section: .about)
  }
  private func showPreferences(section: SettingsSection) {
    status?.closePanel()
    model.refreshServices()
    model.refreshInterfaces()
    if model.powerDetails.knownFanCount == nil {
      Task { await model.preparePowerPanel() }
    }
    if settingsWindowController == nil {
      let controller = AppKitSettingsWindowController(model: model)
      controller.onClose = { [weak self] in self?.settingsWindowController = nil }
      settingsWindowController = controller
    }
    settingsWindowController?.show(section: section)
    NSApp.activate()
  }
  private func installMainMenu() {
    let menu = NSMenu()
    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    let about = NSMenuItem(title: "关于 Flowatt", action: #selector(aboutAction), keyEquivalent: "")
    about.target = self
    appMenu.addItem(about)
    let settings = NSMenuItem(title: "设置…", action: #selector(settingsAction), keyEquivalent: ",")
    settings.target = self
    appMenu.addItem(settings)
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "退出 Flowatt", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    appItem.submenu = appMenu
    menu.addItem(appItem)
    let windowItem = NSMenuItem()
    let windowMenu = NSMenu(title: "窗口")
    let overview = NSMenuItem(title: "概览", action: #selector(overviewAction), keyEquivalent: "1")
    overview.target = self
    windowMenu.addItem(overview)
    let powerSettings = NSMenuItem(
      title: "功率与风扇设置", action: #selector(powerSettingsAction), keyEquivalent: "2")
    powerSettings.target = self
    windowMenu.addItem(powerSettings)
    windowMenu.addItem(.separator())
    let sidebar = NSMenuItem(
      title: "切换边栏", action: #selector(toggleSettingsSidebar), keyEquivalent: "s")
    sidebar.keyEquivalentModifierMask = [.command, .control]
    sidebar.target = self
    windowMenu.addItem(sidebar)
    windowMenu.addItem(.separator())
    windowMenu.addItem(
      withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowItem.submenu = windowMenu
    menu.addItem(windowItem)
    NSApp.mainMenu = menu
  }
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    if menuItem.action == #selector(toggleSettingsSidebar) {
      return settingsWindowController?.isShowing == true
    }
    return true
  }
  @objc private func settingsAction() { showSettings() }
  @objc private func aboutAction() { showAbout() }
  @objc private func toggleSettingsSidebar() { settingsWindowController?.toggleSidebar() }
  @objc private func overviewAction() { status?.showDetails() }
  @objc private func powerSettingsAction() { showPreferences(section: .power) }
  @objc private func willSleep() {
    status?.closePanel()
    model.pause()
  }
  @objc private func didWake() { model.wake() }
  @objc private func screenChanged() { status?.closePanel() }
}
