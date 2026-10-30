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
    widthAnchor.constraint(equalToConstant: PanelMetrics.width).isActive = true

    backdrop.translatesAutoresizingMaskIntoConstraints = false
    addSubview(backdrop)
    pinEdges(backdrop, to: self)
    let insets = NSEdgeInsets(
      top: AppKitPanelLayout.padding, left: AppKitPanelLayout.padding,
      bottom: AppKitPanelLayout.padding, right: AppKitPanelLayout.padding)
    contentHost.translatesAutoresizingMaskIntoConstraints = false
    if let glass = backdrop as? NSGlassEffectView {
      glass.contentView = contentHost
      NSLayoutConstraint.activate([
        contentHost.leadingAnchor.constraint(equalTo: glass.leadingAnchor, constant: insets.left),
        contentHost.trailingAnchor.constraint(
          equalTo: glass.trailingAnchor, constant: -insets.right),
        contentHost.topAnchor.constraint(equalTo: glass.topAnchor, constant: insets.top),
        contentHost.bottomAnchor.constraint(equalTo: glass.bottomAnchor, constant: -insets.bottom),
      ])
    } else {
      backdrop.wantsLayer = true
      backdrop.layer?.cornerRadius = PanelMetrics.cornerRadius
      backdrop.layer?.cornerCurve = .continuous
      backdrop.layer?.masksToBounds = true
      backdrop.addSubview(contentHost)
      pinEdges(contentHost, to: backdrop, insets: insets)
    }
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  func installContent(_ content: NSView) {
    contentHost.addSubview(content)
    pinEdges(content, to: contentHost)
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

final class StatusBadgeView: NSView {
  private let dot = NSView()
  private let label = makeLabel("", font: PanelPalette.text(10, medium: true))

  init() {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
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
    performWithResolvedColors {
      dot.layer?.backgroundColor = color.cgColor
      layer?.backgroundColor = color.withAlphaComponent(0.09).cgColor
    }
    invalidateIntrinsicContentSize()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }
}

final class PanelHeaderView: NSView {
  private let titleLabel: NSTextField
  private let subtitleLabel: NSTextField
  private let badge = StatusBadgeView()
  private let iconTile = NSView()
  private let iconView: NSImageView
  private let accent: NSColor

  init(title: String, subtitle: String, symbol: String, accent: NSColor) {
    self.accent = accent
    titleLabel = makeLabel(title, font: PanelPalette.text(14, medium: true))
    subtitleLabel = makeLabel(subtitle, font: PanelPalette.caption(8), color: .secondaryLabelColor)
    iconView = makeSymbolView(symbol, pointSize: 14, color: accent)
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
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

  func update(title: String? = nil, status: String, available: Bool) {
    if let title { titleLabel.stringValue = title }
    badge.update(text: status, color: available ? accent : .secondaryLabelColor)
  }

  private func refreshTileColor() {
    performWithResolvedColors {
      iconTile.layer?.backgroundColor = accent.withAlphaComponent(0.1).cgColor
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshTileColor()
  }
}

// MARK: - Section heading / divider / card

final class SectionHeadingView: NSView {
  private let iconView: NSImageView
  private let titleLabel: NSTextField
  private let detailLabel: NSTextField

  init(title: String, symbol: String, detail: String? = nil) {
    iconView = makeSymbolView(symbol, pointSize: 11, color: .secondaryLabelColor)
    titleLabel = makeLabel(title, font: PanelPalette.text(12, medium: true))
    detailLabel = makeLabel(detail ?? "", font: PanelPalette.text(10), color: .secondaryLabelColor)
    detailLabel.alignment = .right
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    let row = makeHStack(spacing: 6)
    addRow(iconView, to: row)
    addRow(titleLabel, to: row)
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

  func update(title: String? = nil, detail: String?) {
    if let title { titleLabel.stringValue = title }
    if let detail {
      detailLabel.stringValue = detail
      detailLabel.isHidden = false
    } else {
      detailLabel.isHidden = true
    }
  }
}

final class PanelDividerView: NSView {
  init() {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true
    heightAnchor.constraint(equalToConstant: 1).isActive = true
    refreshColor()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  private func refreshColor() {
    performWithResolvedColors { layer?.backgroundColor = NSColor.separatorColor.cgColor }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColor()
  }
}

final class InsetCardView: NSView {
  init(content: NSView) {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    wantsLayer = true
    layer?.cornerRadius = 14
    layer?.cornerCurve = .continuous
    layer?.borderWidth = 0.5
    addSubview(content)
    pinEdges(content, to: self, insets: NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10))
    refreshColors()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  private func refreshColors() {
    performWithResolvedColors {
      layer?.backgroundColor = PanelPalette.cardBackground.cgColor
      layer?.borderColor = PanelPalette.cardBorder.cgColor
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshColors()
  }
}
