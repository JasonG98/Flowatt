import AppKit
import ServiceManagement
import Testing

@testable import Flowatt

@Suite(.serialized) @MainActor
struct SettingsBehaviorTests {
  @Test func loginErrorAppearsAndDisappearsInGeneralSettings() throws {
    let model = AppModel()
    let page = GeneralSettingsPage(model: model, section: .settings)
    let view = page.view
    let message = "开机自启设置未完成：权限不足"
    model.loginItem.error = message
    page.refresh()
    let label = try #require(
      descendants(of: NSTextField.self, in: view).first { $0.stringValue == message })
    #expect(!label.isHiddenOrHasHiddenAncestor)
    model.loginItem.error = nil
    page.refresh()
    #expect(label.isHidden)
  }

  @Test func loginChangesUseTheFreshAsyncStatus() async {
    let service = LoginService()
    let controller = LoginItemController(service: service)
    let readsAtLaunch = service.synchronousReads
    service.current = .enabled
    await controller.setEnabled(true)
    #expect(controller.status == .enabled)
    #expect(service.registrations == 0)
    await controller.setEnabled(false)
    #expect(controller.status == .notRegistered)
    #expect(service.synchronousReads == readsAtLaunch)
  }

  @Test func interfaceMenuTracksEmptyDisconnectedAndConnectedSelections() throws {
    let model = AppModel()
    let original = model.preferences.interface
    defer { model.preferences.interface = original }
    model.preferences.interface = ""
    let page = NetworkSettingsPage(model: model, section: .network)
    let popup = try #require(
      descendants(of: NSPopUpButton.self, in: page.view).first {
        $0.accessibilityLabel() == "统计的网卡"
      })
    let automatic = "自动 · 所有物理接口"
    #expect(popup.itemTitles == [automatic])
    #expect(popup.titleOfSelectedItem == automatic)

    for name in ["en7", "en8"] {
      model.preferences.interface = name
      page.refresh()
      #expect(popup.itemTitles == [automatic, "\(name) · 未连接"])
      #expect(popup.titleOfSelectedItem == "\(name) · 未连接")
    }
    popup.selectItem(at: 0)
    #expect(popup.sendAction(popup.action, to: popup.target))
    page.refresh()
    #expect(model.preferences.interface.isEmpty)
    #expect(popup.itemTitles == [automatic])

    model.interfaceNames = ["en8": "Ethernet", "en0": "Wi-Fi"]
    model.preferences.interface = "en8"
    page.refresh()
    #expect(popup.itemTitles == [automatic, "Wi-Fi · en0", "Ethernet · en8"])
    #expect(popup.titleOfSelectedItem == "Ethernet · en8")
    model.interfaceNames.removeValue(forKey: "en8")
    page.refresh()
    #expect(popup.titleOfSelectedItem == "en8 · 未连接")
  }

  @Test func unselectedPopupsKeepSamplingAndFanPreferences() throws {
    let model = AppModel()
    let preferences = model.preferences
    let original = (
      preferences.networkInterval, preferences.powerInterval, preferences.fanDuration,
      preferences.bits, preferences.interface
    )
    var statusChanges = 0
    model.onStatusChange = { statusChanges += 1 }
    let pages: [SettingsPageController] = [
      NetworkSettingsPage(model: model, section: .network),
      PowerSettingsPage(model: model, section: .power),
    ]
    for page in pages {
      let popups = descendants(of: NSPopUpButton.self, in: page.view)
      #expect(!popups.isEmpty)
      for popup in popups {
        popup.select(nil)
        try #require(popup.indexOfSelectedItem == -1)
        #expect(popup.sendAction(popup.action, to: popup.target))
      }
    }
    #expect(preferences.networkInterval == original.0)
    #expect(preferences.powerInterval == original.1)
    #expect(preferences.fanDuration == original.2)
    #expect(preferences.bits == original.3)
    #expect(preferences.interface == original.4)
    #expect(statusChanges == 0)
  }

  @Test func fanSwitchRequiresKnownFansAndAllowsStopping() throws {
    let section = FanControlSection(model: AppModel(), openSetup: {})
    var controls = FanControlSection.Controls(
      hasCertificate: true, isOn: false, isBusy: false, waitingForApproval: false,
      registrationStatus: .enabled, registrationDescription: "", hasError: false,
      phase: .automatic, knownFanCount: nil)
    section.refresh(controls, remainingSeconds: nil, message: "")
    let unknown = try #require(descendants(of: NSSwitch.self, in: section.view).first)
    #expect(!unknown.isEnabled)
    controls.knownFanCount = 1
    section.refresh(controls, remainingSeconds: nil, message: "")
    let available = try #require(descendants(of: NSSwitch.self, in: section.view).first)
    #expect(available.isEnabled)
    controls.knownFanCount = 0
    section.refresh(controls, remainingSeconds: nil, message: "")
    #expect(descendants(of: NSSwitch.self, in: section.view).isEmpty)
    #expect(
      descendants(of: NSTextField.self, in: section.view).contains { $0.stringValue == "此 Mac 无风扇" }
    )

    controls.isOn = true
    controls.phase = .maximum
    section.refresh(controls, remainingSeconds: nil, message: "")
    let running = try #require(descendants(of: NSSwitch.self, in: section.view).first)
    #expect(running.state == .on && running.isEnabled)
  }

  @Test func fanCountdownAndTooltipUpdateWithoutReplacingControls() throws {
    _ = NSApplication.shared
    let section = FanControlSection(model: AppModel(), openSetup: {})
    let controls = FanControlSection.Controls(
      hasCertificate: true, isOn: true, isBusy: false, waitingForApproval: false,
      registrationStatus: .enabled, registrationDescription: "", hasError: true,
      phase: .maximum, knownFanCount: 2)
    section.refresh(controls, remainingSeconds: 61, message: "首次报告")
    let toggle = try #require(descendants(of: NSSwitch.self, in: section.view).first)
    let info = try #require(
      descendants(of: NSButton.self, in: section.view).first {
        $0.accessibilityLabel() == "风扇控制错误详情"
      })
    let remaining = try #require(
      descendants(of: NSTextField.self, in: section.view).first {
        $0.stringValue == "2 分钟后恢复"
      })
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 480, height: 120),
      styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = section.view
    window.makeKeyAndOrderFront(nil)
    defer { window.close() }
    var presentations: [NSPopover] = []
    let observer = NotificationCenter.default.addObserver(
      forName: NSPopover.willShowNotification, object: nil, queue: .main
    ) { notification in
      guard let popover = notification.object as? NSPopover else { return }
      MainActor.assumeIsolated { presentations.append(popover) }
    }
    defer { NotificationCenter.default.removeObserver(observer) }
    info.performClick(nil)
    let popover = try #require(presentations.first)
    section.refresh(controls, remainingSeconds: 60, message: "首次报告")
    #expect(remaining.stringValue == "1 分钟后恢复")
    section.refresh(controls, remainingSeconds: 60, message: "更新的报告")
    #expect(remaining.superview?.toolTip == "更新的报告")
    #expect(toggle.isDescendant(of: section.view))
    #expect(info.isDescendant(of: section.view))
    #expect(remaining.isDescendant(of: section.view))
    #expect(popover.isShown)
    let details = try #require(popover.contentViewController?.view)
    #expect(descendants(of: NSTextField.self, in: details).contains { $0.stringValue == "更新的报告" })
    popover.animates = false
    info.performClick(nil)
    #expect(!popover.isShown)
    #expect(presentations.count == 1)
  }

  @Test func repositoryLinksRequireHTTPSAndANonemptyHost() {
    for invalid in ["https://", "https:///source", "http://example.org/source"] {
      #expect(AboutSettingsPage.repositoryURL(from: invalid) == nil)
    }
    let valid = "https://example.org/source"
    #expect(AboutSettingsPage.repositoryURL(from: valid)?.absoluteString == valid)
  }

  @Test func selectedSettingsPageIsTheOnlyChildOfTheDetailContainer() throws {
    _ = NSApplication.shared
    let controller = AppKitSettingsWindowController(model: AppModel())
    controller.show(section: .settings)
    defer { controller.closeWindow() }
    let split = try #require(controller.window?.contentViewController as? NSSplitViewController)
    let detail = try #require(split.splitViewItems.last?.viewController)
    let general = try #require(detail.children.first as? GeneralSettingsPage)
    #expect(general.parent === detail)
    controller.show(section: .power)
    let power = try #require(detail.children.first as? PowerSettingsPage)
    #expect(power.parent === detail)
    #expect(power.view.superview === detail.view)
    #expect(general.parent == nil)
    #expect(general.view.superview == nil)
    controller.show(section: .power)
    #expect(detail.children.count == 1 && detail.children.first === power)
    controller.show(section: .settings)
    #expect(detail.children.count == 1 && detail.children.first === general)
  }

  @Test func togglingSidebarKeepsTheCurrentWindowFrame() throws {
    _ = NSApplication.shared
    let controller = AppKitSettingsWindowController(model: AppModel())
    controller.show(section: .settings)
    defer { controller.closeWindow() }
    let window = try #require(controller.window)
    let split = try #require(window.contentViewController as? NSSplitViewController)
    let sidebar = try #require(split.splitViewItems.first)
    let detail = try #require(split.splitViewItems.last?.viewController)
    let page = try #require(detail.children.first)
    for width: CGFloat in [720, 660, 850] {
      window.setContentSize(NSSize(width: width, height: 440))
      window.layoutIfNeeded()
      let frame = window.frame
      let expandedWidth = detail.view.bounds.width
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0
        controller.toggleSidebar()
      }
      window.layoutIfNeeded()
      #expect(sidebar.isCollapsed)
      #expect(detail.view.bounds.width > expandedWidth, "Window width \(width)")
      #expect(page.view.frame == detail.view.bounds)
      #expect(window.frame == frame)
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0
        controller.toggleSidebar()
      }
      window.layoutIfNeeded()
      #expect(!sidebar.isCollapsed)
      #expect(page.view.frame == detail.view.bounds)
      #expect(window.frame == frame)
    }
  }

  @Test func fanSetupSheetIsNeverQueuedTwiceAndCanReopenAfterEscape() throws {
    _ = NSApplication.shared
    let controller = AppKitSettingsWindowController(model: AppModel())
    controller.show(section: .power)
    defer { controller.closeWindow() }
    let window = try #require(controller.window)
    controller.presentFanSetupSheet()
    let sheet = try #require(window.attachedSheet)
    try #require(sheet.windowController != nil)
    controller.presentFanSetupSheet()
    #expect(window.sheets.count == 1)
    sheet.cancelOperation(nil)
    #expect(window.attachedSheet == nil)
    #expect(sheet.windowController == nil)
    controller.presentFanSetupSheet()
    let reopened = try #require(window.attachedSheet)
    #expect(reopened !== sheet)
    reopened.cancelOperation(nil)
  }
}

@MainActor private final class LoginService: LoginItemService {
  var current: SMAppService.Status = .notRegistered
  var synchronousReads = 0
  var registrations = 0

  var status: SMAppService.Status {
    synchronousReads += 1
    return current
  }

  func readRawStatus() async -> Int { current.rawValue }
  func register() throws {
    registrations += 1
    current = .enabled
  }
  func unregister() async throws { current = .notRegistered }
  func openSettings() {}
}
