import AppKit

// MARK: - Rows / cells / values

final class MetricRowView: NSView {
  private let titleLabel: NSTextField
  private let valueLabel: NSTextField

  init(title: String, value: String = "—") {
    titleLabel = makeLabel(title, font: PanelPalette.text(11), color: .secondaryLabelColor)
    valueLabel = makeLabel(
      value, font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular),
      alignment: .right)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let row = makeHStack(spacing: 12, alignment: .firstBaseline)
    addRow(titleLabel, to: row)
    addRow(makeSpacer(), to: row)
    addRow(valueLabel, to: row)
    addSubview(row)
    pinEdges(row, to: self)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(title: String? = nil, value: String) {
    if let title { titleLabel.stringValue = title }
    valueLabel.stringValue = value
  }
}

final class InstrumentCellView: NSView {
  private let titleLabel: NSTextField
  private let valueLabel: NSTextField
  private let symbolView: NSImageView?

  init(title: String, value: String = "—", symbol: String? = nil) {
    titleLabel = makeLabel(title, font: PanelPalette.text(10), color: .secondaryLabelColor)
    valueLabel = makeLabel(value, font: PanelPalette.number(21, strong: true))
    if let symbol {
      symbolView = makeSymbolView(symbol, pointSize: 10, color: .secondaryLabelColor)
    } else {
      symbolView = nil
    }
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let titleRow = makeHStack(spacing: 4)
    if let symbolView {
      addRow(symbolView, to: titleRow)
      NSLayoutConstraint.activate([
        symbolView.widthAnchor.constraint(equalToConstant: 12),
        symbolView.heightAnchor.constraint(equalToConstant: 12),
      ])
    }
    addRow(titleLabel, to: titleRow)
    let stack = makeVStack(spacing: 3)
    addFill(titleRow, to: stack)
    addFill(valueLabel, to: stack)
    addSubview(stack)
    pinEdges(stack, to: self)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(title: String? = nil, value: String) {
    if let title { titleLabel.stringValue = title }
    valueLabel.stringValue = value
  }
}

/// Big instrument value + unit (48 W / 36 KB/s style).
final class BigInstrumentValueView: NSView {
  private let valueLabel: NSTextField
  private let unitLabel: NSTextField

  init(value: String = "—", unit: String = "", size: CGFloat = 46) {
    valueLabel = makeLabel(value, font: PanelPalette.number(size, strong: true))
    unitLabel = makeLabel(
      unit, font: PanelPalette.caption(size > 40 ? 16 : 12), color: .secondaryLabelColor)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let row = makeHStack(spacing: 5, alignment: .firstBaseline)
    addRow(valueLabel, to: row)
    addRow(unitLabel, to: row)
    addSubview(row)
    pinEdges(row, to: self)
    valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(value: String, unit: String) {
    valueLabel.stringValue = value
    unitLabel.stringValue = unit
  }
}

/// Title + big value block used in the network rate columns.
final class RateBlockView: NSView {
  private let titleLabel: NSTextField
  private let iconView: NSImageView
  private let valueView = BigInstrumentValueView(size: 36)

  init(title: String, symbol: String, color: NSColor) {
    titleLabel = makeLabel(title, font: PanelPalette.text(11, medium: true), color: color)
    iconView = makeSymbolView(symbol, pointSize: 11, color: color)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let titleRow = makeHStack(spacing: 5)
    addRow(iconView, to: titleRow)
    NSLayoutConstraint.activate([
      iconView.widthAnchor.constraint(equalToConstant: 13),
      iconView.heightAnchor.constraint(equalToConstant: 13),
    ])
    addRow(titleLabel, to: titleRow)
    let stack = makeVStack(spacing: 4)
    addRow(titleRow, to: stack)
    addFill(valueView, to: stack)
    addSubview(stack)
    pinEdges(stack, to: self)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(value: String, unit: String) {
    valueView.update(value: value, unit: unit)
  }
}

// MARK: - Footer

final class QuietButton: NSButton {
  private var hovering = false

  init(
    title: String, symbol: String, keyEquivalent: String = "", target: AnyObject?,
    action: Selector?
  ) {
    super.init(frame: .zero)
    self.title = title
    font = PanelPalette.text(11)
    image = PanelPalette.symbol(symbol, pointSize: 11)
    imagePosition = .imageLeading
    imageHugsTitle = true
    isBordered = false
    bezelStyle = .inline
    self.target = target
    self.action = action
    self.keyEquivalent = keyEquivalent
    if !keyEquivalent.isEmpty { keyEquivalentModifierMask = .command }
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true
    layer?.cornerRadius = 8
    layer?.cornerCurve = .continuous
    // Matches the SwiftUI footer: 11 pt label + 6 pt vertical padding on each side.
    heightAnchor.constraint(equalToConstant: 28).isActive = true
    refreshTitle()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas {
      removeTrackingArea(area)
    }
    addTrackingArea(
      NSTrackingArea(
        rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self))
  }

  override func mouseEntered(with event: NSEvent) {
    hovering = true
    refreshTitle()
  }

  override func mouseExited(with event: NSEvent) {
    hovering = false
    refreshTitle()
  }

  private func refreshTitle() {
    let color: NSColor = hovering ? .labelColor : .secondaryLabelColor
    contentTintColor = color
    attributedTitle = NSAttributedString(
      string: title, attributes: [.font: PanelPalette.text(11), .foregroundColor: color])
    performWithResolvedColors {
      layer?.backgroundColor =
        hovering ? NSColor.labelColor.withAlphaComponent(0.06).cgColor : NSColor.clear.cgColor
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshTitle()
  }
}

struct PanelActions {
  let settings: () -> Void
  let about: () -> Void
  let quit: () -> Void
}

final class PanelFooterBar: NSView {
  init(actions: PanelActions) {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let settingsButton = QuietButton(
      title: "设置", symbol: "slider.horizontal.3", keyEquivalent: ",", target: nil,
      action: #selector(handleSettings))
    let aboutButton = QuietButton(
      title: "关于", symbol: "info.circle", target: nil, action: #selector(handleAbout))
    let quitButton = QuietButton(
      title: "退出", symbol: "power", keyEquivalent: "q", target: nil, action: #selector(handleQuit))
    for button in [settingsButton, aboutButton, quitButton] {
      button.target = self
    }
    settingsButton.toolTip = "设置 · ⌘,"
    aboutButton.toolTip = "关于 Flowatt"
    quitButton.toolTip = "退出 Flowatt · ⌘Q"
    settingsButton.setAccessibilityLabel("设置")
    aboutButton.setAccessibilityLabel("关于")
    quitButton.setAccessibilityLabel("退出")
    self.actions = actions
    let row = makeHStack(spacing: 4)
    addRow(settingsButton, to: row)
    addRow(makeSpacer(), to: row)
    addRow(aboutButton, to: row)
    addRow(makeSpacer(), to: row)
    addRow(quitButton, to: row)
    let stack = makeVStack(spacing: 9)
    addFill(PanelDividerView(), to: stack)
    addFill(row, to: stack)
    addSubview(stack)
    pinEdges(stack, to: self)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  private var actions: PanelActions?

  @objc private func handleSettings() { actions?.settings() }
  @objc private func handleAbout() { actions?.about() }
  @objc private func handleQuit() { actions?.quit() }
}
