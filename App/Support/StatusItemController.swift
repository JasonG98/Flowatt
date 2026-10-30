import AppKit
import FlowattCore

/// Pure, Equatable snapshot of what a menu-bar item shows. AppKit is only touched when the
/// snapshot differs from the last applied one, so idle ticks stop rewriting attributes.
struct NetworkMenuBarPresentation: Equatable {
  struct Display: Equatable {
    var download: String
    var upload: String
    var length: CGFloat
  }
  struct Text: Equatable {
    var accessibilityLabel: String
  }
  var display: Display
  var text: Text

  static let length: CGFloat = 70
  static let toolTip =
    "Flowatt 网络 · 上方绿点为下载，下方红点为上传；无流量时变暗。\n点击查看详情，右键打开菜单"

  static func make(network: NetworkSample, error: String?, bits: Bool) -> Self {
    let available = error == nil
    let display = Display(
      download: available
        ? DisplayFormat.statusRate(network.download, bits: bits) : "—",
      upload: available
        ? DisplayFormat.statusRate(network.upload, bits: bits) : "—",
      length: Self.length)
    let text = Text(
      accessibilityLabel: available
        ? "Flowatt 网络，下载 \(DisplayFormat.rate(network.download, bits: bits))，上传 \(DisplayFormat.rate(network.upload, bits: bits))"
        : "Flowatt 网络，数据暂不可用")
    return Self(display: display, text: text)
  }
}

/// Pure, Equatable snapshot of the power item. `display` decides the image and item width;
/// `text` carries the precise hover/accessibility strings that change faster than the image.
struct PowerMenuBarPresentation: Equatable {
  struct Display: Equatable {
    var value: String
    var forced: Bool
  }
  struct Text: Equatable {
    var accessibilityLabel: String
    var toolTip: String
  }
  var display: Display
  var text: Text

  static func make(watts: Double?, forced: Bool, source: String) -> Self {
    let value = DisplayFormat.statusWattValue(watts)
    let precise = DisplayFormat.watts(watts)
    return Self(
      display: Display(value: value, forced: forced),
      text: Text(
        accessibilityLabel:
          "Flowatt 整机功耗 \(precise)\(forced ? "，风扇强制模式" : "")",
        toolTip: "Flowatt 功率 · \(precise) · \(source)"))
  }

  /// The menu bar image is unchanged from the previous image-based width calculation.
  static func image(for display: Display) -> NSImage {
    PowerStatusImage.make(value: display.value, forced: display.forced)
  }
  static func length(forImage image: NSImage) -> CGFloat { image.size.width + 2 }
}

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

final class StatusItemController: NSObject {
  private let model: AppModel
  private let panel: MenuBarPanel
  private var networkItem: NSStatusItem?
  private var powerItem: NSStatusItem?
  /// 一次门控覆盖文本、圆点、菜单栏外观与增强对比度：任一变化才重建预栅格化位图。
  private var networkImageGate = PresentationGate<NetworkStatusImage.Content>()
  private var networkTextGate = PresentationGate<NetworkMenuBarPresentation.Text>()
  private var powerDisplayGate = PresentationGate<PowerMenuBarPresentation.Display>()
  private var powerTextGate = PresentationGate<PowerMenuBarPresentation.Text>()
  private var networkToolTipApplied = false
  var openSettings: (() -> Void)?
  var openAbout: (() -> Void)?
  init(model: AppModel) {
    self.model = model
    panel = MenuBarPanel(model: model)
    super.init()
  }

  func update() {
    if model.preferences.showNetwork && networkItem == nil {
      // D 渲染：圆点烘焙进位图，不再给按钮添加 NetworkActivityView 子视图。
      networkItem = makeItem(action: #selector(networkClicked))
      networkImageGate.reset()
      networkTextGate.reset()
      networkToolTipApplied = false
    }
    if !model.preferences.showNetwork, let item = networkItem {
      NSStatusBar.system.removeStatusItem(item)
      networkItem = nil
      networkImageGate.reset()
      networkTextGate.reset()
      networkToolTipApplied = false
      panel.close()
    }
    if (model.preferences.showPower || model.fanControl.status.isForced) && powerItem == nil {
      powerItem = makeItem(action: #selector(powerClicked))
      powerDisplayGate.reset()
      powerTextGate.reset()
    }
    if !model.preferences.showPower && !model.fanControl.status.isForced, let item = powerItem {
      NSStatusBar.system.removeStatusItem(item)
      powerItem = nil
      powerDisplayGate.reset()
      powerTextGate.reset()
      panel.close()
    }
    if let item = networkItem {
      // Constant for the lifetime of the item, so it is written once.
      if !networkToolTipApplied, let button = item.button {
        button.toolTip = NetworkMenuBarPresentation.toolTip
        networkToolTipApplied = true
      }
      let presentation = NetworkMenuBarPresentation.make(
        network: model.network, error: model.networkError, bits: model.preferences.bits)
      let activity = NetworkStatusImage.activity(
        download: model.network.download, upload: model.network.upload,
        available: model.networkError == nil)
      let appearance = item.button?.effectiveAppearance ?? NSApp.effectiveAppearance
      let content = NetworkStatusImage.Content(
        download: presentation.display.download,
        upload: presentation.display.upload,
        downloadActive: activity.download,
        uploadActive: activity.upload,
        isDark: NetworkStatusImage.isDark(appearance),
        increasedContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
      // 文本、圆点、深浅色外观或增强对比度变化 → 重建一次位图；否则不触碰按钮。
      if networkImageGate.shouldWrite(content) {
        if item.length != presentation.display.length { item.length = presentation.display.length }
        item.button?.image = NetworkStatusImage.make(content)
        item.button?.imagePosition = .imageOnly
      }
      if networkTextGate.shouldWrite(presentation.text) {
        item.button?.setAccessibilityLabel(presentation.text.accessibilityLabel)
      }
    }
    if let item = powerItem {
      let presentation = PowerMenuBarPresentation.make(
        watts: model.power.systemWatts, forced: model.fanControl.status.isForced,
        source: model.power.source)
      if powerDisplayGate.shouldWrite(presentation.display) {
        let image = PowerMenuBarPresentation.image(for: presentation.display)
        let width = PowerMenuBarPresentation.length(forImage: image)
        if item.length != width { item.length = width }
        item.button?.image = image
        item.button?.imagePosition = .imageOnly
      }
      if powerTextGate.shouldWrite(presentation.text) {
        item.button?.setAccessibilityLabel(presentation.text.accessibilityLabel)
        item.button?.toolTip = presentation.text.toolTip
      }
    }
  }
  func closePanel() { panel.close() }
  func showDetails(_ kind: PanelKind) {
    clicked(kind, item: kind == .network ? networkItem : powerItem)
  }
  private func makeItem(action: Selector) -> NSStatusItem {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.target = self
    item.button?.action = action
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    return item
  }
  @objc private func networkClicked() { clicked(.network, item: networkItem) }
  @objc private func powerClicked() { clicked(.power, item: powerItem) }
  private func clicked(_ kind: PanelKind, item: NSStatusItem?) {
    guard let item, let button = item.button else { return }
    if NSApp.currentEvent?.type == .rightMouseUp
      || NSApp.currentEvent?.modifierFlags.contains(.control) == true
    {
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
    } else if panel.isOpen && model.visiblePanel == kind {
      panel.close()
    } else {
      // Panel presentation refreshes registration state exactly once (AppModel.openPanel).
      panel.show(
        kind: kind, relativeTo: button,
        settings: { [weak self] in self?.settings() }, about: { [weak self] in self?.about() },
        quit: { [weak self] in self?.quit() })
    }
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
