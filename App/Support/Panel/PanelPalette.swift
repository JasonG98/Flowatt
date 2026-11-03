import AppKit

// MARK: - Panel palette & metrics (domain-specific: panel geometry, colours and fonts)

/// Panel geometry shared with `MenuBarPanel`. Width is the merged panel's 560 pt layout.
enum PanelMetrics {
  static let cornerRadius: CGFloat = 24
  static let width: CGFloat = 560
}

enum AppKitPanelLayout {
  static let padding: CGFloat = 18
  static let contentWidth: CGFloat = PanelMetrics.width - padding * 2
  static let columnGap: CGFloat = 24
  /// The merged panel uses two equal columns separated by the gap.
  static let columnWidth: CGFloat = (contentWidth - columnGap) / 2
}

enum PanelPalette {
  /// Network / downstream accent, also resolved by the menu-bar renderer.
  static let downloadPair: (light: UInt32, dark: UInt32) = (0x0F_7A_74, 0x4F_D6_C9)
  /// Secondary series (upstream) and any de-emphasised data.
  static let uploadPair: (light: UInt32, dark: UInt32) = (0x6E_6E_73, 0x98_98_9D)
  static let download = dynamic(downloadPair)
  static let upload = dynamic(uploadPair)
  /// Energy accent (power chart, battery ring, power module icons).
  static let energy = dynamic(light: 0xA9_66_0B, dark: 0xEB_B3_5F)
  /// Status colours are only used for state, never for data series.
  static let stateOK = dynamic(light: 0x1D_7A_3C, dark: 0x4C_D9_7B)
  static let stateCritical = dynamic(light: 0xB0_31_2B, dark: 0xFF_6B_60)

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

  /// Builds an appearance-adaptive colour. Layer-backed views must re-resolve it in
  /// `viewDidChangeEffectiveAppearance` (see `AppearanceAwareView.applyLayerColors`).
  static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
    NSColor(name: nil) { appearance in
      color(isDark(appearance) ? dark : light)
    }
  }

  static func dynamic(_ pair: (light: UInt32, dark: UInt32)) -> NSColor {
    dynamic(light: pair.light, dark: pair.dark)
  }

  /// Resolves a pair for renderers that cannot use an appearance-adaptive `NSColor`
  /// (the menu-bar bitmap bakes its colours into a raster).
  static func resolved(_ pair: (light: UInt32, dark: UInt32), isDark: Bool) -> NSColor {
    color(isDark ? pair.dark : pair.light)
  }

  static func isDark(_ appearance: NSAppearance) -> Bool {
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
  }

  private static func color(_ value: UInt32) -> NSColor {
    NSColor(
      srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
      green: CGFloat((value >> 8) & 0xFF) / 255,
      blue: CGFloat(value & 0xFF) / 255,
      alpha: 1)
  }
}
