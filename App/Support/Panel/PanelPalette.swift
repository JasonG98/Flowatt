import AppKit
import FlowattCore

// MARK: - Panel palette & metrics (AppKit replacement for FlowattStyle)

/// Panel geometry shared with `MenuBarPanel` (was defined by the removed SwiftUI
/// `PanelComponents.swift`; values are unchanged so panel placement parity is preserved).
enum PanelMetrics {
  static let cornerRadius: CGFloat = 24
  static let width: CGFloat = 380
}

enum AppKitPanelLayout {
  static let padding: CGFloat = 18
  static let contentWidth: CGFloat = PanelMetrics.width - padding * 2
}

enum PanelPalette {
  static let energy = NSColor.systemTeal
  static let download = NSColor.systemTeal
  static let upload = NSColor.systemOrange

  static func text(_ size: CGFloat = 12, medium: Bool = false) -> NSFont {
    NSFont(name: medium ? "PingFangSC-Medium" : "PingFangSC-Regular", size: size)
      ?? .systemFont(ofSize: size, weight: medium ? .medium : .regular)
  }

  static func number(_ size: CGFloat, strong: Bool = false) -> NSFont {
    NSFont(name: strong ? "AvenirNextCondensed-DemiBold" : "AvenirNextCondensed-Medium", size: size)
      ?? .monospacedDigitSystemFont(ofSize: size, weight: strong ? .bold : .medium)
  }

  static func caption(_ size: CGFloat = 10) -> NSFont {
    NSFont(name: "AvenirNext-Medium", size: size) ?? .systemFont(ofSize: size, weight: .medium)
  }

  static func symbol(
    _ name: String, pointSize: CGFloat, weight: NSFont.Weight = .medium
  ) -> NSImage? {
    let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
    return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
      .withSymbolConfiguration(configuration)
  }

  static var cardBackground: NSColor { NSColor.labelColor.withAlphaComponent(0.035) }
  static var cardBorder: NSColor { NSColor.labelColor.withAlphaComponent(0.045) }
  static var insetBackground: NSColor { NSColor.labelColor.withAlphaComponent(0.03) }
}

// MARK: - Small builders

func makeLabel(
  _ text: String = "", font: NSFont, color: NSColor = .labelColor,
  alignment: NSTextAlignment = .left
) -> NSTextField {
  let field = NSTextField(labelWithString: text)
  field.font = font
  field.textColor = color
  field.alignment = alignment
  field.lineBreakMode = .byTruncatingTail
  field.translatesAutoresizingMaskIntoConstraints = false
  return field
}

func makeSymbolView(
  _ name: String, pointSize: CGFloat, weight: NSFont.Weight = .medium,
  color: NSColor? = nil
) -> NSImageView {
  let view = NSImageView()
  view.image = PanelPalette.symbol(name, pointSize: pointSize, weight: weight)
  view.imageScaling = .scaleProportionallyDown
  view.translatesAutoresizingMaskIntoConstraints = false
  if let color { view.contentTintColor = color }
  return view
}

func makeSpacer() -> NSView {
  let view = NSView()
  view.translatesAutoresizingMaskIntoConstraints = false
  view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
  view.setContentHuggingPriority(NSLayoutConstraint.Priority(1), for: .vertical)
  view.setContentCompressionResistancePriority(NSLayoutConstraint.Priority(1), for: .horizontal)
  return view
}

func makeVStack(spacing: CGFloat = 0) -> NSStackView {
  let stack = NSStackView()
  stack.orientation = .vertical
  stack.alignment = .leading
  stack.spacing = spacing
  stack.translatesAutoresizingMaskIntoConstraints = false
  return stack
}

func makeHStack(spacing: CGFloat = 0, alignment: NSLayoutConstraint.Attribute = .centerY)
  -> NSStackView
{
  let stack = NSStackView()
  stack.orientation = .horizontal
  stack.alignment = alignment
  stack.spacing = spacing
  stack.translatesAutoresizingMaskIntoConstraints = false
  return stack
}

/// Adds a child to a vertical stack and makes it span the full content width.
@discardableResult
func addFill(_ view: NSView, to stack: NSStackView, spacingAfter: CGFloat? = nil) -> NSView {
  stack.addArrangedSubview(view)
  if let spacingAfter { stack.setCustomSpacing(spacingAfter, after: view) }
  view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
  return view
}

@discardableResult
func addRow(_ view: NSView, to stack: NSStackView, spacingAfter: CGFloat? = nil) -> NSView {
  stack.addArrangedSubview(view)
  if let spacingAfter { stack.setCustomSpacing(spacingAfter, after: view) }
  return view
}

func pinEdges(_ child: NSView, to parent: NSView, insets: NSEdgeInsets = NSEdgeInsets()) {
  child.translatesAutoresizingMaskIntoConstraints = false
  NSLayoutConstraint.activate([
    child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: insets.left),
    child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -insets.right),
    child.topAnchor.constraint(equalTo: parent.topAnchor, constant: insets.top),
    child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -insets.bottom),
  ])
}

extension NSView {
  /// Resolve dynamic NSColor values against the current appearance before writing them
  /// into layer-backed properties (CALayer colors don't re-resolve on appearance change).
  func performWithResolvedColors(_ body: () -> Void) {
    effectiveAppearance.performAsCurrentDrawingAppearance(body)
  }
}
