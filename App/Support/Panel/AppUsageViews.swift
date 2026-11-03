import AppKit
import FlowattCore

/// Fixed three-row block showing the apps that used the most bandwidth in the last window.
///
/// Rows always exist so the panel height never changes as apps appear or disappear; empty rows
/// render as a dim dash. The block is only visible while the merged detail panel is open.
final class AppUsageRowsView: NSView {
  private let rowViews: [AppUsageRowView] = (0..<3).map { _ in AppUsageRowView() }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
    let stack = makeVStack(spacing: 4)
    for row in rowViews { addFill(row, to: stack) }
    addSubview(stack)
    pinEdges(stack, to: self)
    heightAnchor.constraint(equalToConstant: 74).isActive = true
    update(rows: [], bits: false)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(rows: [AppUsageRow], bits: Bool) {
    for (index, rowView) in rowViews.enumerated() {
      rowView.update(row: rows.indices.contains(index) ? rows[index] : nil, bits: bits)
    }
  }
}

final class AppUsageRowView: AppearanceAwareView {
  private let iconView = NSImageView()
  private let nameLabel = makeLabel("", font: PanelPalette.text(11, medium: true))
  private let valueLabel = makeLabel("", font: PanelPalette.number(12, strong: true))
  private let unitLabel = makeLabel("", font: PanelPalette.caption(9), color: .secondaryLabelColor)
  private var row: AppUsageRow?

  private static let fallbackIcon: NSImage? =
    makeSymbolImage("app.fill", pointSize: 11, weight: .regular)
    ?? makeSymbolImage("circle.fill", pointSize: 11, weight: .regular)

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    heightAnchor.constraint(equalToConstant: 22).isActive = true
    iconView.translatesAutoresizingMaskIntoConstraints = false
    iconView.imageScaling = .scaleProportionallyDown
    iconView.wantsLayer = true
    iconView.layer?.cornerRadius = 4
    iconView.layer?.cornerCurve = .continuous
    iconView.layer?.masksToBounds = true
    setAccessibilityElement(false)

    let rate = makeHStack(spacing: 2, alignment: .firstBaseline)
    addRow(valueLabel, to: rate)
    addRow(unitLabel, to: rate)
    valueLabel.setContentHuggingPriority(.required, for: .horizontal)
    unitLabel.setContentHuggingPriority(.required, for: .horizontal)

    let content = makeHStack(spacing: 7)
    addRow(iconView, to: content)
    addRow(nameLabel, to: content)
    addRow(makeSpacer(), to: content)
    addRow(rate, to: content)
    addSubview(content)
    pinEdges(content, to: self, insets: NSEdgeInsets(top: 0, left: 6, bottom: 0, right: 6))
    NSLayoutConstraint.activate([
      iconView.widthAnchor.constraint(equalToConstant: 16),
      iconView.heightAnchor.constraint(equalToConstant: 16),
    ])
    nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    update(row: nil, bits: false)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(row: AppUsageRow?, bits: Bool) {
    self.row = row
    guard let row else {
      iconView.image = Self.fallbackIcon
      iconView.contentTintColor = .tertiaryLabelColor
      nameLabel.stringValue = "—"
      nameLabel.textColor = .tertiaryLabelColor
      valueLabel.stringValue = ""
      unitLabel.stringValue = ""
      toolTip = nil
      setAccessibilityElement(false)
      needsDisplay = true
      return
    }
    iconView.image = row.icon ?? Self.fallbackIcon
    iconView.contentTintColor = row.icon == nil ? .tertiaryLabelColor : nil
    nameLabel.stringValue = row.name
    nameLabel.textColor = .labelColor
    let text = DisplayFormat.rate(row.total, bits: bits)
    let parts = DisplayFormat.parts(text)
    valueLabel.stringValue = parts.value
    unitLabel.stringValue = parts.unit
    let share = Int((row.share * 100).rounded())
    toolTip =
      "\(row.name)\n↓ \(DisplayFormat.rate(row.download, bits: bits))  ↑ "
      + "\(DisplayFormat.rate(row.upload, bits: bits)) · 占当前 \(share)%"
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("\(row.name)，\(text)")
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let radius: CGFloat = 5
    let background = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
    PanelPalette.cardBackground.setFill()
    background.fill()
    guard let row, row.fillFraction > 0 else { return }
    NSGraphicsContext.saveGraphicsState()
    background.addClip()
    let width = bounds.width * min(1, row.fillFraction)
    let downloadWidth = width * row.downloadFraction
    PanelPalette.download.withAlphaComponent(0.16).setFill()
    NSRect(x: 0, y: 0, width: downloadWidth, height: bounds.height).fill()
    PanelPalette.upload.withAlphaComponent(0.13).setFill()
    NSRect(x: downloadWidth, y: 0, width: width - downloadWidth, height: bounds.height).fill()
    NSGraphicsContext.restoreGraphicsState()
  }
}
