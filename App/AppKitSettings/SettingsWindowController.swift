import AppKit

/// Owns the AppKit settings window: native split-view sidebar, toolbar, four pages and the
/// fan setup sheet. Created lazily on first use and released by the app delegate on close.
@MainActor
final class AppKitSettingsWindowController: NSWindowController, NSWindowDelegate {
  private let model: AppModel
  private let splitViewController = NSSplitViewController()
  private let sidebarController = SettingsSidebarController()
  private let detailContainer = NSViewController()
  private var pages: [SettingsSection: SettingsPageController] = [:]
  private var currentSection: SettingsSection = .settings
  private var refresher: ObservationRefresher?
  private var built = false
  private var sheetController: FanSetupSheetController?
  private var sidebarItem: NSSplitViewItem?
  var onClose: (() -> Void)?

  init(model: AppModel) {
    self.model = model
    super.init(window: nil)
    sidebarController.onSelect = { [weak self] section in
      self?.select(section)
    }
  }

  required init?(coder: NSCoder) { fatalError("not supported") }

  var isShowing: Bool { window?.isVisible == true }

  func show(section: SettingsSection) {
    buildIfNeeded()
    select(section)
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    refreshVisiblePage()
  }

  func presentFanSetupSheet() {
    buildIfNeeded()
    guard let window else { return }
    window.makeKeyAndOrderFront(nil)
    let sheet = FanSetupSheetController(control: model.fanControl, parent: window)
    sheetController = sheet
    sheet.present()
  }

  func closeWindow() {
    window?.performClose(nil)
  }

  func toggleSidebar() {
    guard let item = sidebarItem, let window else { return }
    // Collapsing the sidebar must keep the window size, matching the previous SwiftUI
    // behaviour (acceptance recorded 10 rounds at a stable 720x440). AppKit resizes the
    // window asynchronously around the split-view animation, so restore the frame after
    // the animation and once more after layout settles.
    let frame = window.frame
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.2
      item.animator().isCollapsed.toggle()
    }
    for delay in [0.3, 0.6] {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
        guard let window = self?.window else { return }
        if window.frame != frame {
          window.setFrame(frame, display: true)
        }
      }
    }
  }

  // MARK: - Window construction

  private func buildIfNeeded() {
    guard !built else { return }
    built = true

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 720, height: 440),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "Flowatt"
    window.toolbarStyle = .unified
    window.contentMinSize = NSSize(width: 660, height: 400)
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.delegate = self
    window.center()
    self.window = window

    let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarController)
    sidebarItem.minimumThickness = 190
    sidebarItem.maximumThickness = 220
    sidebarItem.canCollapse = true
    sidebarItem.collapseBehavior = .preferResizingSiblingsWithFixedSplitView
    splitViewController.addSplitViewItem(sidebarItem)
    self.sidebarItem = sidebarItem

    detailContainer.view = NSView()
    let detailItem = NSSplitViewItem(viewController: detailContainer)
    detailItem.minimumThickness = 420
    splitViewController.addSplitViewItem(detailItem)

    window.contentViewController = splitViewController
    window.setContentSize(NSSize(width: 720, height: 440))
    window.toolbar = makeToolbar()

    let refresher = ObservationRefresher(
      read: { [weak self] in self?.readObservables() },
      fire: { [weak self] in self?.refreshVisiblePage() })
    self.refresher = refresher
    refresher.start()
  }

  private func makeToolbar() -> NSToolbar {
    let toolbar = NSToolbar(identifier: "io.flowatt.settings")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.allowsUserCustomization = false
    return toolbar
  }

  /// Reads every observed property so the refresher re-arms on any settings-relevant change.
  private func readObservables() {
    _ = model.loginItem.status
    _ = model.loginItem.isBusy
    _ = model.loginItem.error
    _ = model.loginItem.isRegistered
    _ = model.fanControl.status
    _ = model.fanControl.registrationStatus
    _ = model.fanControl.isBusy
    _ = model.fanControl.waitingForApproval
    _ = model.fanControl.error
    _ = model.fanControl.hasCertificate
    _ = model.preferences.showNetwork
    _ = model.preferences.showPower
    _ = model.preferences.bits
    _ = model.preferences.networkInterval
    _ = model.preferences.powerInterval
    _ = model.preferences.interface
    _ = model.preferences.fanDuration
    _ = model.interfaceNames
    _ = model.powerDetails.knownFanCount
  }

  private func page(for section: SettingsSection) -> SettingsPageController {
    if let page = pages[section] { return page }
    let page: SettingsPageController
    switch section {
    case .settings: page = GeneralSettingsPage(model: model, section: section)
    case .network: page = NetworkSettingsPage(model: model, section: section)
    case .power: page = PowerSettingsPage(model: model, section: section)
    case .about: page = AboutSettingsPage(model: model, section: section)
    }
    pages[section] = page
    return page
  }

  private func select(_ section: SettingsSection) {
    let page = page(for: section)
    if currentSection != section || detailContainer.view.subviews.isEmpty {
      for subview in detailContainer.view.subviews { subview.removeFromSuperview() }
      let pageView = page.view
      pageView.frame = detailContainer.view.bounds
      pageView.autoresizingMask = [.width, .height]
      detailContainer.view.addSubview(pageView)
      currentSection = section
      sidebarController.select(section)
    }
    page.refresh()
  }

  private func refreshVisiblePage() {
    guard built else { return }
    page(for: currentSection).refresh()
  }

  // MARK: - NSWindowDelegate

  func windowWillClose(_ notification: Notification) {
    refresher?.stop()
    if let sheet = window?.attachedSheet {
      window?.endSheet(sheet)
    }
    sheetController = nil
    onClose?()
  }
}

extension AppKitSettingsWindowController: NSToolbarDelegate {
  func toolbar(
    _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    guard itemIdentifier == .toggleSidebar else { return nil }
    let item = NSToolbarItem(itemIdentifier: itemIdentifier)
    item.label = "切换边栏"
    item.paletteLabel = "切换边栏"
    item.toolTip = "显示或隐藏边栏"
    item.image = NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "切换边栏")
    item.isNavigational = true
    item.target = self
    item.action = #selector(toggleSidebarAction)
    return item
  }

  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.toggleSidebar]
  }

  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.toggleSidebar]
  }

  @objc private func toggleSidebarAction() { toggleSidebar() }
}

extension NSToolbarItem.Identifier {
  static let toggleSidebar = NSToolbarItem.Identifier("io.flowatt.settings.toggleSidebar")
}
