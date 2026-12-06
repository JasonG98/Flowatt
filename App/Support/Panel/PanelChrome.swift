import AppKit

// MARK: - Glass shell

/// Which backdrop the panel uses. Glass is the default; the opaque fallback preserves the
/// previous SwiftUI `PanelSurface` behavior for Reduce Transparency / Increase Contrast.
enum PanelBackdropStyle: Equatable {
  case glass
  case opaque

  static func resolve(reduceTransparency: Bool, increaseContrast: Bool) -> PanelBackdropStyle {
    reduceTransparency || increaseContrast ? .opaque : .glass
  }

  @MainActor
  static func systemDefault() -> PanelBackdropStyle {
    resolve(
      reduceTransparency: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency,
      increaseContrast: NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
  }
}

/// Root of an AppKit panel: glass shell (macOS 26+) with the previous SwiftUI `PanelSurface`
/// fallbacks. The width is fixed; the height is derived from the content's Auto Layout fitting size.
final class PanelRootView: NSView {
  private let contentHost: NSView
  private let backdrop: NSView

  init(backdropStyle: PanelBackdropStyle? = nil) {
    contentHost = NSView()
    let style = backdropStyle ?? PanelBackdropStyle.systemDefault()
    var backdropView: NSView
    switch style {
    case .glass:
      let glass = NSGlassEffectView()
      glass.style = .regular
      glass.cornerRadius = PanelMetrics.cornerRadius
      glass.effectIsInteractive = false
      backdropView = glass
    case .opaque:
      backdropView = OpaqueBackdropView()
    }
    backdrop = backdropView
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true
    // Shape the window's root backing surface as well as the glass child. This clipping
    // existed on the old NSHostingView; without it, the compositor can expose square corners
    // behind the rounded glass even when a window-content screenshot looks correct.
    clipsToBounds = true
    layer?.cornerRadius = PanelMetrics.cornerRadius
    layer?.cornerCurve = .continuous
    layer?.masksToBounds = true
    widthAnchor.constraint(equalToConstant: PanelMetrics.width).isActive = true

    backdrop.translatesAutoresizingMaskIntoConstraints = false
    addSubview(backdrop)
    pinEdges(backdrop, to: self)
    contentHost.translatesAutoresizingMaskIntoConstraints = false
    if let glass = backdrop as? NSGlassEffectView {
      // Glass pins its contentView to its own bounds. Keep that host full-size and apply
      // padding to the content inside it; insetting the host conflicts with AppKit's edges.
      glass.contentView = contentHost
    } else {
      backdrop.wantsLayer = true
      backdrop.layer?.cornerRadius = PanelMetrics.cornerRadius
      backdrop.layer?.cornerCurve = .continuous
      backdrop.layer?.masksToBounds = true
      backdrop.addSubview(contentHost)
      pinEdges(contentHost, to: backdrop)
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func installContent(_ content: NSView) {
    contentHost.addSubview(content)
    let padding = AppKitPanelLayout.padding
    pinEdges(
      content, to: contentHost,
      insets: NSEdgeInsets(top: padding, left: padding, bottom: padding, right: padding))
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    backdrop.needsDisplay = true
  }
}

final class OpaqueBackdropView: NSView {
  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(
      roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5),
      xRadius: PanelMetrics.cornerRadius, yRadius: PanelMetrics.cornerRadius)
    NSColor.windowBackgroundColor.setFill()
    path.fill()
    NSColor.separatorColor.setStroke()
    path.lineWidth = 1
    path.stroke()
  }
}

// MARK: - Header / badge

final class StatusBadgeView: AppearanceAwareView {
  private let dot = NSView()
  private var dotColor = NSColor.secondaryLabelColor
  private let label = makeLabel("", font: PanelPalette.text(10, medium: true))

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.cornerCurve = .continuous
    dot.translatesAutoresizingMaskIntoConstraints = false
    dot.wantsLayer = true
    dot.layer?.cornerRadius = 2.5
    let row = makeHStack(spacing: 5)
    addRow(dot, to: row)
    addRow(label, to: row)
    addSubview(row)
    pinEdges(row, to: self, insets: NSEdgeInsets(top: 4, left: 9, bottom: 4, right: 9))
    NSLayoutConstraint.activate([
      dot.widthAnchor.constraint(equalToConstant: 5),
      dot.heightAnchor.constraint(equalToConstant: 5),
      heightAnchor.constraint(equalToConstant: 20),
    ])
    update(text: "", color: .secondaryLabelColor)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(text: String, color: NSColor) {
    label.stringValue = text
    label.textColor = .labelColor
    dotColor = color
    applyLayerColors()
    invalidateIntrinsicContentSize()
  }

  override func applyLayerColors() {
    performWithResolvedColors {
      dot.layer?.backgroundColor = dotColor.cgColor
      // Status is not a data series: keep the badge neutral and only colour the dot.
      layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.06).cgColor
    }
  }
}

final class PanelHeaderView: NSView {
  private let badge = StatusBadgeView()
  private let iconTile = NSView()
  private let iconView: NSImageView
  private let subtitleLabel: NSTextField
  private let accent: NSColor

  init(title: String, symbol: String, accent: NSColor) {
    self.accent = accent
    iconView = makeSymbolView(symbol, pointSize: 14, color: accent)
    subtitleLabel = makeLabel("", font: PanelPalette.caption(8), color: .secondaryLabelColor)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let titleLabel = makeLabel(title, font: PanelPalette.text(14, medium: true))
    iconTile.translatesAutoresizingMaskIntoConstraints = false
    iconTile.wantsLayer = true
    iconTile.layer?.cornerRadius = 10
    iconTile.layer?.cornerCurve = .continuous
    iconTile.addSubview(iconView)
    NSLayoutConstraint.activate([
      iconTile.widthAnchor.constraint(equalToConstant: 32),
      iconTile.heightAnchor.constraint(equalToConstant: 32),
      iconView.centerXAnchor.constraint(equalTo: iconTile.centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: iconTile.centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 16),
      iconView.heightAnchor.constraint(equalToConstant: 16),
    ])
    let titles = makeVStack(spacing: 0)
    addRow(titleLabel, to: titles)
    addRow(subtitleLabel, to: titles)
    let row = makeHStack(spacing: 9)
    addRow(iconTile, to: row)
    addRow(titles, to: row)
    addRow(makeSpacer(), to: row)
    addRow(badge, to: row)
    addSubview(row)
    pinEdges(row, to: self)
    refreshTileColor()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(status: String, available: Bool) {
    badge.update(text: status, color: available ? PanelPalette.stateOK : .secondaryLabelColor)
  }

  func update(subtitle: String) {
    subtitleLabel.stringValue = subtitle
  }

  private func refreshTileColor() {
    iconTile.applyResolvedLayerColors(background: accent.withAlphaComponent(0.1))
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshTileColor()
  }
}

// MARK: - Section heading / divider / card

final class SectionHeadingView: NSView {
  private let detailLabel: NSTextField

  init(title: String, symbol: String, detail: String? = nil) {
    let iconView = makeSymbolView(symbol, pointSize: 11, color: .secondaryLabelColor)
    detailLabel = makeLabel(
      detail ?? "", font: PanelPalette.text(10), color: .secondaryLabelColor)
    detailLabel.alignment = .right
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let row = makeHStack(spacing: 6)
    addRow(iconView, to: row)
    addRow(makeLabel(title, font: PanelPalette.text(12, medium: true)), to: row)
    addRow(makeSpacer(), to: row)
    addRow(detailLabel, to: row)
    addSubview(row)
    pinEdges(row, to: self)
    if detail == nil { detailLabel.isHidden = true }
    NSLayoutConstraint.activate([
      iconView.widthAnchor.constraint(equalToConstant: 13),
      iconView.heightAnchor.constraint(equalToConstant: 13),
    ])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func update(detail: String?) {
    if let detail {
      detailLabel.stringValue = detail
      detailLabel.isHidden = false
    } else {
      detailLabel.isHidden = true
    }
  }
}

final class PanelDividerView: AppearanceAwareView {
  /// `height` is the only height constraint this view installs; callers that need a taller
  /// divider (vertical column separators) pass it here instead of adding a second one.
  init(height: CGFloat = 1) {
    super.init(frame: .zero)
    wantsLayer = true
    heightAnchor.constraint(equalToConstant: height).isActive = true
    applyLayerColors()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func applyLayerColors() {
    applyResolvedLayerColors(background: .separatorColor)
  }
}

/// 1 pt vertical divider between two side-by-side panel columns.
func makeDividerColumn(height: CGFloat = 44) -> NSView {
  let column = makeVStack(spacing: 0)
  let divider = PanelDividerView(height: height)
  divider.widthAnchor.constraint(equalToConstant: 1).isActive = true
  return addRow(divider, to: column)
}

/// Rounded inner card used by the detail panels: 14 pt radius, 0.5 pt border and the shared
/// card palette. `contentHost` carries the content with the same padding the cards used before.
class PanelCardView: AppearanceAwareView {
  let contentHost = NSView()

  init(insets: NSEdgeInsets) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.cornerCurve = .continuous
    layer?.borderWidth = 0.5
    addSubview(contentHost)
    pinEdges(contentHost, to: self, insets: insets)
    applyLayerColors()
  }

  convenience init(content: NSView) {
    self.init(insets: NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10))
    contentHost.addSubview(content)
    pinEdges(content, to: contentHost)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func applyLayerColors() {
    applyResolvedLayerColors(
      background: PanelPalette.cardBackground, border: PanelPalette.cardBorder)
  }
}
