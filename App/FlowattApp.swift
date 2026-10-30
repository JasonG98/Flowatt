import AppKit
import SwiftUI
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

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
  private let model = AppModel()
  private var status: StatusItemController?
  private var settingsWindow: NSWindow?
  private let settingsNavigation = SettingsNavigation()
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
      settingsNavigation.showsFanSetup = true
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
    settingsNavigation.selection = section
    if settingsWindow == nil {
      settingsWindow = makeWindow(
        title: "Flowatt", view: SettingsWindowView(model: model, navigation: settingsNavigation))
    }
    NSApp.activate()
    settingsWindow?.makeKeyAndOrderFront(nil)
  }
  private func makeWindow<Content: View>(title: String, view: Content) -> NSWindow {
    let controller = NSHostingController(rootView: view)
    // Let NavigationSplitView provide the native title and sidebar toolbar.
    controller.sceneBridgingOptions = .all
    // The window owns its minimum size. A root SwiftUI minimum can become the
    // detail column's minimum while collapsed and force growth on expansion.
    controller.sizingOptions = []
    let window = NSWindow(contentViewController: controller)
    window.title = title
    window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    window.toolbarStyle = .unified
    window.contentMinSize = NSSize(width: 660, height: 400)
    window.setContentSize(NSSize(width: 720, height: 440))
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.delegate = self
    window.center()
    return window
  }
  func windowWillClose(_ notification: Notification) {
    guard let window = notification.object as? NSWindow else { return }
    window.contentViewController = nil
    if window === settingsWindow {
      settingsNavigation.showsFanSetup = false
      settingsWindow = nil
    }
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
    let network = NSMenuItem(title: "网络详情", action: #selector(networkAction), keyEquivalent: "1")
    network.target = self
    windowMenu.addItem(network)
    let power = NSMenuItem(title: "功率详情", action: #selector(powerAction), keyEquivalent: "2")
    power.target = self
    windowMenu.addItem(power)
    windowMenu.addItem(.separator())
    windowMenu.addItem(
      withTitle: "关闭", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    windowItem.submenu = windowMenu
    menu.addItem(windowItem)
    NSApp.mainMenu = menu
  }
  @objc private func settingsAction() { showSettings() }
  @objc private func aboutAction() { showAbout() }
  @objc private func networkAction() { status?.showDetails(.network) }
  @objc private func powerAction() { status?.showDetails(.power) }
  @objc private func willSleep() {
    status?.closePanel()
    model.pause()
  }
  @objc private func didWake() { model.wake() }
  @objc private func screenChanged() { status?.closePanel() }
}
