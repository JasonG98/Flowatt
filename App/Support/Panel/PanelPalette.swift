import AppKit

// MARK: - Panel palette & metrics (domain-specific: panel geometry, colours and fonts)

/// Panel geometry shared with `MenuBarPanel`. Values are unchanged from the SwiftUI panels so
/// panel placement parity is preserved.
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

  static var cardBackground: NSColor { NSColor.labelColor.withAlphaComponent(0.035) }
  static var cardBorder: NSColor { NSColor.labelColor.withAlphaComponent(0.045) }
}
