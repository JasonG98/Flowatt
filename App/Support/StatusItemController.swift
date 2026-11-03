import AppKit
import FlowattCore

/// Applies an Equatable value exactly once per change. The first value always writes;
/// repeating the same value does not. No time-based throttling is involved.
struct PresentationGate<Value: Equatable> {
  private(set) var applied: Value?

  mutating func shouldWrite(_ value: Value) -> Bool {
    guard value != applied else { return false }
    applied = value
    return true
  }

  mutating func reset() { applied = nil }
}

/// Owns the single merged menu-bar item and its menu.
///
/// The item shows up to three readings in one 22 pt row: download/upload on two lines and the
/// system wattage on the right. Its width is fixed per content mode so the menu bar never
/// jitters while values change. The image is non-template because it bakes coloured activity
/// dots; text and power glyphs are drawn with the menu-bar foreground colour.
final class StatusItemController: NSObject {
  private let model: AppModel
  private let panel: MenuBarPanel
  private var item: NSStatusItem?
  private var imageGate = PresentationGate<MergedStatusImage.Content>()
  private var textGate = PresentationGate<MergedMenuBarPresentation.Text>()
  var openSettings: (() -> Void)?
  var openAbout: (() -> Void)?

  init(model: AppModel) {
    self.model = model
    panel = MenuBarPanel(model: model)
    super.init()
  }

  func update() {
    let item = ensureItem()
    guard let button = item.button else { return }
    let presentation = MergedMenuBarPresentation.make(
      network: model.network,
      error: model.networkError,
      bits: model.preferences.bits,
      watts: model.power.systemWatts,
      forced: model.fanControl.status.isForced,
      source: model.power.source,
      preference: model.preferences.menuBarContent)

    let appearance = button.effectiveAppearance
    let content = MergedStatusImage.Content(
      display: presentation.display,
      isDark: PanelPalette.isDark(appearance),
      increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
    if imageGate.shouldWrite(content) {
      let length = MergedStatusImage.length(for: presentation.display.mode)
      if item.length != length {
        item.length = length
      }
      button.image = MergedStatusImage.make(content)
      button.imagePosition = .imageOnly
    }
    if textGate.shouldWrite(presentation.text) {
      button.setAccessibilityLabel(presentation.text.accessibilityLabel)
      button.toolTip = presentation.text.toolTip
    }
  }

  func closePanel() { panel.close() }

  /// Opens or closes the merged detail panel (Cmd-1 and the left-click action share this).
  func showDetails() { clicked() }

  private func ensureItem() -> NSStatusItem {
    if let item { return item }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.target = self
    item.button?.action = #selector(clicked)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    self.item = item
    return item
  }

  @objc private func clicked() {
    guard let item, let button = item.button else { return }
    if NSApp.currentEvent?.type == .rightMouseUp
      || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    {
      showMenu(item: item, button: button)
    } else if panel.isOpen {
      panel.close()
    } else {
      panel.show(
        relativeTo: button,
        settings: { [weak self] in self?.settings() },
        quit: { [weak self] in self?.quit() })
    }
  }

  private func showMenu(item: NSStatusItem, button: NSStatusBarButton) {
    panel.close()
    let menu = NSMenu()
    for (title, action, key) in [
      ("设置…", #selector(settings), ","), ("关于 Flowatt", #selector(about), ""),
      ("退出 Flowatt", #selector(quit), "q"),
    ] {
      let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
      entry.target = self
      menu.addItem(entry)
    }
    item.menu = menu
    button.performClick(nil)
    item.menu = nil
  }

  @objc private func settings() {
    panel.close()
    openSettings?()
  }

  @objc private func about() {
    panel.close()
    openAbout?()
  }

  @objc private func quit() { NSApp.terminate(nil) }
}
