import AppKit

/// Pre-rasterized image for the single merged menu-bar item.
///
/// The item keeps the coloured activity dots, so it cannot be a template image: the text and
/// power glyphs are drawn with the menu-bar foreground colour for the effective appearance,
/// exactly like the previous network image.
enum MergedStatusImage {
  static let height: CGFloat = 22
  /// Bitmap is rasterized at 2x: retina menu bars blit it 1:1, 1x screens scale it down.
  static let rasterScale: CGFloat = 2
  static let textFont = NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .medium)
  static let powerValueFont = NSFont.monospacedDigitSystemFont(ofSize: 14, weight: .regular)
  static let powerUnitFont = NSFont.systemFont(ofSize: 11, weight: .regular)

  static let dotDiameter: CGFloat = 4
  static let dotX: CGFloat = 3
  static let dividerX: CGFloat = 64
  static let powerStart: CGFloat = 68
  static let powerIconWidth: CGFloat = 9
  static let dimmedAlpha: CGFloat = 0.2
  static let increasedContrastDimmedAlpha: CGFloat = 0.35

  /// Rows are baseline-aligned with the current network item: download above, upload below.
  static let downloadTextY: CGFloat = 11
  static let uploadTextY: CGFloat = 0
  static let downloadDotY: CGFloat = 14.5
  static let uploadDotY: CGFloat = 3.5

  struct Content: Equatable {
    var display: MergedMenuBarPresentation.Display
    var isDark: Bool
    var increasedContrast: Bool
  }

  static func length(for mode: MenuBarContent) -> CGFloat {
    switch mode {
    case .all: 118
    case .network: 70
    case .power: 54
    }
  }

  static func make(_ content: Content) -> NSImage {
    let display = content.display
    let size = NSSize(width: length(for: display.mode), height: height)
    let textColor: NSColor = content.isDark ? .white : .black
    let dimmedColor = textColor.withAlphaComponent(
      content.increasedContrast ? increasedContrastDimmedAlpha : dimmedAlpha)
    let downloadColor = PanelPalette.resolved(PanelPalette.downloadPair, isDark: content.isDark)
    let uploadColor = PanelPalette.resolved(PanelPalette.uploadPair, isDark: content.isDark)

    return makeStatusImage(size: size, isTemplate: false, scale: rasterScale) {
      if display.mode != .power {
        drawNetworkRows(
          content, textColor: textColor, dimmedColor: dimmedColor,
          downloadColor: downloadColor, uploadColor: uploadColor, width: size.width)
      }
      if display.mode == .all {
        textColor.withAlphaComponent(0.20).setFill()
        NSRect(x: dividerX, y: 4, width: 1, height: 14).fill()
      }
      if display.mode != .network {
        drawPower(content, textColor: textColor, width: size.width)
      }
    }
  }

  private static func drawNetworkRows(
    _ content: Content, textColor: NSColor, dimmedColor: NSColor,
    downloadColor: NSColor, uploadColor: NSColor, width: CGFloat
  ) {
    let display = content.display
    let textEnd = display.mode == .all ? dividerX - 4 : width - 10
    let rows: [(text: String, baseline: CGFloat, dotY: CGFloat, active: Bool, color: NSColor)] = [
      (display.download, downloadTextY, downloadDotY, display.downloadActive, downloadColor),
      (display.upload, uploadTextY, uploadDotY, display.uploadActive, uploadColor),
    ]
    for row in rows {
      let attributed = NSAttributedString(
        string: row.text,
        attributes: [.font: textFont, .foregroundColor: textColor])
      let textSize = attributed.size()
      attributed.draw(
        at: NSPoint(x: textEnd - textSize.width, y: row.baseline))

      (row.active ? row.color : dimmedColor).setFill()
      NSBezierPath(
        ovalIn: NSRect(
          x: dotX, y: row.dotY - dotDiameter / 2, width: dotDiameter, height: dotDiameter)
      ).fill()
    }
  }

  private static func drawPower(
    _ content: Content, textColor: NSColor, width: CGFloat
  ) {
    let display = content.display
    let rightEdge = width - 3
    let attributed = NSMutableAttributedString(
      string: display.powerValue,
      attributes: [.font: powerValueFont, .foregroundColor: textColor])
    if !display.powerValue.isEmpty {
      attributed.addAttribute(
        .kern, value: 0.5, range: NSRange(location: attributed.length - 1, length: 1))
    }
    attributed.append(
      NSAttributedString(
        string: "W",
        attributes: [.font: powerUnitFont, .foregroundColor: textColor]))
    let textSize = attributed.size()
    attributed.draw(
      at: NSPoint(x: rightEdge - textSize.width, y: floor((height - textSize.height) / 2)))

    let iconSize = NSSize(width: powerIconWidth, height: 9)
    let iconX = display.mode == .power ? 3 : powerStart
    if let symbol = symbol(forced: display.forced, color: textColor) {
      let rect = NSRect(
        x: iconX, y: floor((height - iconSize.height) / 2), width: iconSize.width,
        height: iconSize.height)
      symbol.draw(in: rect)
    }
  }

  private static func symbol(forced: Bool, color: NSColor) -> NSImage? {
    let name = forced ? "fan.fill" : "bolt.fill"
    guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) else {
      return nil
    }
    let configuration = NSImage.SymbolConfiguration(
      pointSize: 9, weight: .regular
    ).applying(NSImage.SymbolConfiguration(paletteColors: [color]))
    return image.withSymbolConfiguration(configuration)
  }
}
